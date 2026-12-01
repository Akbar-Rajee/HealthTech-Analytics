# Phase 5 verification

## Fresh rebuilds

Each run started from `docker compose down -v`, then the given load script, then
the layer build. Nothing was carried between runs, so the first of them also
proves the layer can be created in an empty database.

| scale | extract | encounters in fact | build | validation | audit balances | writes to clinical | answers vs previous build |
|---|---|---|---|---|---|---|---|
| given | M04_Resources | 138,436 | 22 s | passed | yes | 0 | not compared |
| default (3.6x) | data/scaled/x3.6 | 498,270 | 61 s | passed | yes | 0 | identical |
| 3x default (10.8x) | data/scaled/x10.8 | 1,494,377 | 187 s | passed | yes | 0 | identical |

Logs: `given_reset.log`, `given_load.log`, `given_build.log`, `x3.6_load.log`,
`x3.6_build.log`, `x10.8_load.log`, `x10.8_build.log`.

Writes to clinical were measured with `pg_stat_user_tables`
(`n_tup_ins`, `n_tup_upd`, `n_tup_del` for every `clinical` table) before and
after each build. The diffs are empty:
`clinical_stats_diff.txt`, `x3.6_clinical_diff.txt`, `x10.8_clinical_diff.txt`.

Answers from the rebuilt layer are byte-identical to the previous build's
answers (`diff -r`): `x3.6_answers_match.txt` and `x10.8_answers_match.txt` are
empty. The build and the questions are deterministic on the same extract.

## Before and after

Same machine, same PostgreSQL 16 settings (`shared_buffers` 16 MB,
`work_mem` 4 MB), median of three warm runs plus one cold run. Before is the
clinical schema, after is the layer.

| scale | question | before warm | before cold | after warm | after cold | speedup |
|---|---|---|---|---|---|---|
| 3.6x | q1 volume | 1.362 s | 1.323 s | 0.003 s | 0.004 s | 454x |
| 3.6x | q2 conditions + treatments | 1.080 s | 1.094 s | 0.130 s | 0.119 s | 8.3x |
| 3.6x | q3 readmission | 0.292 s | 0.297 s | 0.002 s | 0.003 s | 146x |
| 3.6x | q4 revenue | 0.290 s | 0.320 s | 0.002 s | 0.004 s | 145x |
| 10.8x | q1 volume | 5.605 s | 5.615 s | 0.006 s | 0.006 s | 934x |
| 10.8x | q2 conditions + treatments | 5.146 s | 4.954 s | 0.167 s | 0.147 s | 30.8x |
| 10.8x | q3 readmission | 0.908 s | 0.853 s | 0.003 s | 0.003 s | 303x |
| 10.8x | q4 revenue | 0.918 s | 0.953 s | 0.002 s | 0.003 s | 459x |

Raw: `comparison.csv`, `results/baseline/*/summary.csv`,
`results/reporting/verify_x3.6/summary.csv`,
`results/reporting/verify_x10.8/summary.csv`.

Every layer question is inside the 1 s warm and 3 s cold budget at both scales.
Before the layer, the default scale misses the warm budget on q1 (1.362 s) and
q2 (1.080 s), and the naive readmission query times out at 120 s at all three
scales (`results/baseline/*/summary.csv`, `q3_readmission_naive`).

The q1 and q3 speedups are inflated by timer resolution: 2 to 6 ms is close to
what psql can resolve, so treat those as "flat, not measurable" rather than a
precise ratio.

## What the comparison does and does not show

The questions are the same, but two answer definitions changed by design. q2
counts designated-primary diagnosis and procedure pairs (ADR-002), and q3
excludes transfers, expired and planned discharges from the primary index while
carrying the unfiltered rate in sensitivity columns (Phase 2 decision). The
timings compare the same question answered two ways; row counts are only
compared where the definition did not change.

## Caveats

- q2 varies between runs: 0.111 s to 0.179 s warm across the measurements in
  this repository. The median warm is 0.130 s at 3.6x and 0.167 s at 10.8x.
- Cold means the container restarted; the host page cache is not dropped, so
  cold is not a true cold cache.
- Load time was not re-timed in this phase; build times are wall clock measured
  by `scripts/build_reporting.sh`.
- The before numbers are the saved Phase 1 and Phase 2 runs on this machine and
  these settings, not re-run in this phase.

## Independent clinical-side check

The q1 and q4 answers were also recomputed from `clinical.*` alone, with only
the documented duplicate and orphan exclusions carried over, and compared with
the published layer at both scales (`sql/independent/`,
`scripts/check_independent_answers.sh`). q4 matches row for row. q1 matches on
every key and every encounter count; the patient count is short in the layer
because 92 encounter patient ids have no row in `clinical.patients` and the
fact's foreign key nulls them (95 specialty-month-visit-type groups, so 88 of
864 rows at 3.6x and 89 at 10.8x differ). The comparison, the raw answers and
the rebuild logs are in `results/05_verify/independent/summary.md`.

## Provided tests

The brief and the working agreement refer to test scripts in the bundle.
`M04_Resources` contains only `schema.sql`, `load.sql` and `data/`, and no test
file exists anywhere in the repository or its history. Nothing here recreates
one, because a guessed suite would not be the provided test. The layer's own
`sql/reporting/validate.sql` and `sql/reporting/audit.sql` ran on every rebuild
above and are recorded in the build logs.
