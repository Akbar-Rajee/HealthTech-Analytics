#!/usr/bin/env python3
"""Time a set of SQL files against the loaded database.

Warm runs are repeated and reported as a median. One cold run follows a database
restart, which empties shared buffers but not the host page cache; that limit is
recorded in the metadata and must be stated wherever these numbers appear.

A query file may start with `-- measure-timeout: <seconds>` and
`-- measure-warm: <runs>` to override the defaults for that one query. A query
that exceeds its budget is recorded as a timeout, its plan is captured without
ANALYZE, and the database is restarted to clear the abandoned backend.
"""

from __future__ import annotations

import argparse
import csv
import pathlib
import re
import statistics
import subprocess
import time

ROOT = pathlib.Path(__file__).resolve().parent
# psql appends a (00:01.235) suffix once a statement passes one second.
TIME_LINE = re.compile(r"^Time:\s+([\d.]+)\s+ms", re.MULTILINE)
PSQL = [
    "docker", "compose", "exec", "-T", "db", "sh", "-c",
    'exec psql -X -q -A -t -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"',
]
TABLE_SQL = """
SELECT 'encounters' AS table_name, count(*) FROM clinical.encounters
UNION ALL SELECT 'patients',   count(*) FROM clinical.patients
UNION ALL SELECT 'diagnoses',  count(*) FROM clinical.diagnoses
UNION ALL SELECT 'procedures', count(*) FROM clinical.procedures
UNION ALL SELECT 'billing',    count(*) FROM clinical.billing
ORDER BY 1
"""
SETTINGS_SQL = """
SELECT name || ' = ' || setting
FROM pg_settings
WHERE name IN ('shared_buffers', 'work_mem', 'effective_cache_size',
               'max_parallel_workers_per_gather', 'random_page_cost')
ORDER BY name
"""


def run_psql(
    sql: str, timeout: float, require_timing: bool = True
) -> tuple[float | None, float, str, str]:
    # The budget is enforced by the server, not by killing the client: on Windows
    # a killed docker CLI leaves its pipe open and the wait never returns.
    prelude = f"SET statement_timeout = '{timeout * 1000:.0f}ms';\n"
    started = time.monotonic()
    try:
        proc = subprocess.run(
            PSQL, input=prelude + sql, capture_output=True, text=True, timeout=timeout + 180
        )
    except subprocess.TimeoutExpired:
        return None, (time.monotonic() - started) * 1000, "", "timeout"
    wall_ms = (time.monotonic() - started) * 1000
    stderr = proc.stderr or ""
    if "statement timeout" in stderr:
        return None, wall_ms, proc.stdout, f"timeout after {timeout:.0f} s"
    if proc.returncode != 0:
        return None, wall_ms, proc.stdout, stderr.strip() or "failed"
    if not require_timing:
        return None, wall_ms, proc.stdout, ""
    matches = TIME_LINE.findall(proc.stdout)
    if not matches:
        return None, wall_ms, proc.stdout, stderr.strip() or "no timing line"
    return float(matches[-1]), wall_ms, proc.stdout, ""


def docker_compose(*args: str, timeout: float = 240) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["docker", "compose", *args], capture_output=True, text=True, timeout=timeout
    )


def wait_ready(timeout: float = 180) -> None:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if docker_compose("exec", "-T", "db", "pg_isready").returncode == 0:
            return
        time.sleep(2)
    raise SystemExit("database did not become ready")


def restart_db() -> None:
    docker_compose("restart", "db")
    wait_ready()


def collect_meta() -> str:
    lines = [f"measured_at = {time.strftime('%Y-%m-%d %H:%M:%S %z')}"]
    version = run_psql("SELECT version();\n", 30)[2].strip()
    lines.append(f"server = {version}")
    lines.append("settings:")
    lines.extend("  " + line for line in run_psql(SETTINGS_SQL, 30)[2].splitlines())
    lines.append("row counts:")
    for line in run_psql(TABLE_SQL, 600)[2].splitlines():
        table, count = line.split("|")
        lines.append(f"  {table} = {int(count):,}")
    hardware = docker_compose("exec", "-T", "db", "sh", "-c", "nproc; head -1 /proc/meminfo")
    lines.append("container:")
    lines.extend("  " + line for line in hardware.stdout.splitlines())
    lines.append("cold run method: docker compose restart db, then the first run after the restart")
    lines.append("cold run limit: shared buffers are empty; the host page cache is not dropped")
    return "\n".join(lines) + "\n"


def directives(sql: str) -> tuple[float | None, int | None]:
    timeout = None
    warm = None
    for line in sql.splitlines():
        if not line.startswith("--"):
            continue
        body = line[2:].strip()
        if body.startswith("measure-timeout:"):
            timeout = float(body.split(":", 1)[1])
        elif body.startswith("measure-warm:"):
            warm = int(body.split(":", 1)[1])
    return timeout, warm


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--queries", default="sql/baseline")
    parser.add_argument("--out", default="results/baseline")
    parser.add_argument("--label", default="given")
    parser.add_argument("--warm", type=int, default=5)
    parser.add_argument("--timeout", type=float, default=900)
    parser.add_argument("--explain", dest="explain", action="store_true", default=True)
    parser.add_argument("--no-explain", dest="explain", action="store_false")
    args = parser.parse_args()

    query_dir = ROOT / args.queries
    files = sorted(query_dir.glob("*.sql"))
    if not files:
        raise SystemExit(f"no .sql files in {query_dir}")

    out_dir = ROOT / args.out / args.label
    explain_dir = out_dir / "explain"
    explain_dir.mkdir(parents=True, exist_ok=True)

    wait_ready()
    (out_dir / "meta.txt").write_text(collect_meta(), encoding="utf-8")

    raw_path = out_dir / "runs.txt"
    summary: list[dict[str, object]] = []

    def note(line: str) -> None:
        with raw_path.open("a", encoding="utf-8") as handle:
            handle.write(line + "\n")
        print(line, flush=True)

    raw_path.write_text("", encoding="utf-8")
    note(f"label = {args.label}")

    for path in files:
        sql = path.read_text(encoding="utf-8").strip()
        stem = path.stem
        query_timeout, query_warm = directives(sql)
        budget = query_timeout or args.timeout
        runs_wanted = query_warm or args.warm

        note(f"===== {stem} (budget {budget:.0f}s, {runs_wanted} warm runs) =====")

        warm: list[float] = []
        failure = ""
        for run in range(1, runs_wanted + 1):
            server_ms, wall_ms, _, error = run_psql("\\timing on\n" + sql + "\n", budget)
            if error:
                failure = error
                note(f"warm {run}: {error} after {wall_ms / 1000:.1f} s")
                break
            warm.append(server_ms)
            note(f"warm {run}: {server_ms / 1000:.3f} s server, {wall_ms / 1000:.1f} s wall")

        cold_ms: float | None = None
        if not failure:
            restart_db()
            server_ms, wall_ms, _, error = run_psql("\\timing on\n" + sql + "\n", budget)
            if error:
                failure = error
                note(f"cold: {error} after {wall_ms / 1000:.1f} s")
            else:
                cold_ms = server_ms
                note(f"cold: {server_ms / 1000:.3f} s server, {wall_ms / 1000:.1f} s wall")
        else:
            # Clear the backend abandoned by the killed client before moving on.
            restart_db()

        summary.append(
            {
                "query": stem,
                "status": failure or "ok",
                "warm_runs": len(warm),
                "median_warm_s": round(statistics.median(warm) / 1000, 3) if warm else "",
                "min_warm_s": round(min(warm) / 1000, 3) if warm else "",
                "max_warm_s": round(max(warm) / 1000, 3) if warm else "",
                "cold_s": round(cold_ms / 1000, 3) if cold_ms is not None else "",
            }
        )

        if args.explain:
            statement = sql.rstrip().rstrip(";")
            if failure:
                plan_sql = "EXPLAIN\n" + statement + ";\n"
                header = f"plan only, not executed: {failure}\n"
            else:
                plan_sql = "EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)\n" + statement + ";\n"
                header = "measured plan\n"
            _, _, output, error = run_psql(plan_sql, budget, require_timing=False)
            (explain_dir / f"{stem}.txt").write_text(
                header + (output if not error else f"{error}\n{output}"), encoding="utf-8"
            )
        note("")

    with (out_dir / "summary.csv").open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=list(summary[0]))
        writer.writeheader()
        writer.writerows(summary)

    print(f"raw output in {out_dir}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
