#!/usr/bin/env bash
# Build the reporting layer into the inactive schema, validate it, then swap the
# published views in one transaction. Safe to rerun: each run rebuilds from the
# extract and leaves the previous build in place for rollback.
set -euo pipefail
cd "$(dirname "$0")/.."
export MSYS2_ARG_CONV_EXCL='*'

psql_run() {
    docker compose exec -T db sh -c \
        'exec psql -X -q -A -t -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" "$@"' -- "$@"
}

label=
while [ $# -gt 0 ]; do
    case "$1" in
        --label) label=$2; shift 2 ;;
        *) echo "unknown argument: $1" >&2; exit 64 ;;
    esac
done

# No default label: the gate is only meaningful against a named scale.
if [ -z "$label" ]; then
    echo "--label is required: the scale the loaded extract came from (given, x3.6, x10.8)" >&2
    exit 64
fi

has_view=$(psql_run -c "SELECT to_regclass('reporting.fact_encounter') IS NOT NULL")
has_view=$(printf '%s' "$has_view" | tr -d '[:space:]')
if [ "$has_view" = "t" ]; then
    uses_a=$(psql_run -c "SELECT pg_get_viewdef('reporting.fact_encounter'::regclass) LIKE '%reporting_a.%'")
    uses_a=$(printf '%s' "$uses_a" | tr -d '[:space:]')
    if [ "$uses_a" = "t" ]; then target=reporting_b; else target=reporting_a; fi
else
    target=reporting_a
fi
mkdir -p results/reporting
log=results/reporting/build.log
echo "===== $(date -u '+%Y-%m-%d %H:%M:%S') building $target at $label =====" >> "$log"

# The gate runs first: a drifted extract is caught in seconds instead of after a
# four-minute build, and the published views never move (ADR-005).
set +e
score_out=$(./scripts/scorecard.sh --label "$label" --build-schema "$target")
score_rc=$?
set -e
printf '%s\n' "$score_out" | tee -a "$log"
if [ "$score_rc" -eq 3 ]; then
    echo "build blocked at $label; published views left on the previous build" \
        | tee -a "$log" >&2
    exit 3
elif [ "$score_rc" -ne 0 ]; then
    echo "build stopped: the scorecard refused this run at $label" | tee -a "$log" >&2
    exit "$score_rc"
fi
echo "building $target"
run_id=$(printf '%s\n' "$score_out" | sed -n 's/^[[:space:]]*DQ_RUN|//p' | tr -d '[:space:]')
if [ -z "$run_id" ]; then
    echo "the scorecard printed no run id; nothing published" | tee -a "$log" >&2
    exit 1
fi

started=$(date +%s)
psql_run -v build_schema="$target" -f /work/sql/reporting/schema.sql
psql_run -v build_schema="$target" -f /work/sql/reporting/build.sql
psql_run -v build_schema="$target" -f /work/sql/reporting/validate.sql 2>&1 | tee -a "$log"
psql_run -v build_schema="$target" -1 -f /work/sql/reporting/publish.sql
finished=$(date +%s)
./scripts/scorecard.sh --mark-published "$run_id" --label "$label"

psql_run -v build_schema="$target" -f /work/sql/reporting/audit.sql | tee -a "$log"

{
    echo "built $target in $((finished - started)) s"
    psql_run -c "SELECT 'encounters = ' || count(*) FROM $target.fact_encounter
UNION ALL SELECT 'diagnoses = ' || count(*) FROM $target.fact_diagnosis
UNION ALL SELECT 'procedures = ' || count(*) FROM $target.fact_procedure
UNION ALL SELECT 'billing = ' || count(*) FROM $target.fact_billing
UNION ALL SELECT 'bridge = ' || count(*) FROM $target.bridge_diagnosis_procedure
UNION ALL SELECT 'readmit index = ' || sum(index_stays) FROM $target.mart_readmission"
} | tee -a results/reporting/build.log
