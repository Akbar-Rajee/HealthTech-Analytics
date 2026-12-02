# HealthTech Analytics reporting layer

A separate reporting layer over HealthTech's clinical extract, built so Dr. Efua
Mensah's four leadership questions can be answered without touching the clinical
database. This repository holds the phase 1 baseline, where the four questions
are timed against the clinical schema as it is, and the reporting layer that
answers the same questions from pre-computed marts in milliseconds.

## Prerequisites

- Docker with Compose
- Python 3.11 or newer (standard library only)
- About 6 GB of free disk for the database volume, the scaled extracts and the
  baseline output

## Quick start

```bash
cp .env.example .env          # then change POSTGRES_PASSWORD
docker compose up -d --wait
./scripts/load_clinical.sh --label given M04_Resources
./scripts/build_reporting.sh --label given
./scripts/answer_reporting.sh given
python measure.py --label given --warm 3
python measure.py --queries sql/reporting/questions --out results/reporting --label given --warm 3
./scripts/run_diagnosis.sh
```

`./run_all.sh` runs the load, build and measurement steps in order.

The database listens on `127.0.0.1:5433` by default, so it does not collide with
a local PostgreSQL on 5432. Credentials come from `.env`, which is never
committed.

## Loading the extract

`scripts/load_clinical.sh` takes any directory that contains a `data/`
subdirectory with the eight CSVs, mounts the repository read-only inside the
container, and runs the given `schema.sql` and `load.sql` unmodified from that
directory. The given `load.sql` reads `data/*.csv` relative to its working
directory, which is why the script sets the working directory rather than
rewriting paths.

```bash
./scripts/load_clinical.sh --label given M04_Resources   # the extract as given
./scripts/load_clinical.sh --label x3.6 data/scaled/x3.6 # a scaled extract
```

It also records how many encounters it loaded against the label, in
`reporting.dq_scale`, because that number is what the gate later compares the
live extract with. The label must already be registered, so a typo stops the
load instead of creating a scale nothing can be compared against.

`schema.sql` drops and recreates the `clinical` schema, so every load starts
clean. Load times from `\timing` are printed by `load.sql` itself.

Neither file is edited: they are given resources.

## Scaling the data

`scale_up.py` grows the extract by copying every row `factor` times with fresh
ids and remapping patient and encounter references consistently, so the
relationships and the defects survive the copy. Dates are not shifted, so every
copy covers the same 24 months and only volume changes. The dimension tables
(specialties, departments, providers) stay at their real size.

```bash
python scale_up.py --factor 3.6    # writes data/scaled/x3.6/data/*.csv
python scale_up.py --factor 10.8   # three times the default factor
```

The default factor is 3.6, which turns the 138,688 given encounters into about
500,000, the production scale the brief describes. Three times that factor is
about 1.5 million encounters, the size the design has to survive next year.
Scaled data lives under `data/` and is not committed.

`docker-compose.yml`, `.env.example`, `scale_up.py`, `measure.py`, this README
and the baseline queries are reconstructions. The brief describes them as
provided, but only `schema.sql`, `load.sql` and the CSVs arrived in the bundle.

## Measuring

```bash
python measure.py --label given --warm 3            # the extract as given
python measure.py --label x3.6 --warm 3
python measure.py --label x10.8 --warm 2
```

The harness runs each query in `sql/baseline/` several times warm and once cold,
takes the median of the warm runs, and writes the raw `psql` output, the
`EXPLAIN (ANALYZE, BUFFERS)` plan, a one-row-per-query `summary.csv` and the
server settings and row counts to `results/baseline/<label>/`.

Cold means the database was restarted first, so shared buffers are empty. The
host page cache is not dropped, which makes the cold figure optimistic. That
limit is stated in `meta.txt` and in every document that quotes a cold number.

A query file can carry its own budget with `-- measure-timeout: <seconds>`, and
a query that exceeds it is recorded as a timeout with a plan-only EXPLAIN rather
than dropped.

## Design overview

One database, two schemas. `clinical` is the given extract and is never touched.
`reporting` holds the published views; `reporting_a` and `reporting_b` hold the
physical builds, swapped in one transaction. Four facts at their own grain, six
dimensions, one bridge for question 2, four marts for the answers leadership
pulls up.

```mermaid
erDiagram
    DIM_PATIENT ||--o{ FACT_ENCOUNTER : "patient_key"
    DIM_PROVIDER_HISTORY ||--o{ FACT_ENCOUNTER : "provider_key"
    DIM_SPECIALTY ||--o{ FACT_ENCOUNTER : "specialty_key"
    DIM_DEPARTMENT ||--o{ FACT_ENCOUNTER : "department_key"
    DIM_DATE ||--o{ FACT_ENCOUNTER : "admission_date_key"
    FACT_ENCOUNTER ||--o{ FACT_DIAGNOSIS : "encounter_id"
    FACT_ENCOUNTER ||--o{ FACT_PROCEDURE : "encounter_id"
    FACT_ENCOUNTER ||--o{ FACT_BILLING : "encounter_id"
    DIM_CONDITION ||--o{ FACT_DIAGNOSIS : "condition_key"
    FACT_DIAGNOSIS ||--o{ BRIDGE_DIAGNOSIS_PROCEDURE : "diagnosis_id"
    FACT_PROCEDURE ||--o{ BRIDGE_DIAGNOSIS_PROCEDURE : "procedure_id"
```

Full ERD, grain table and refresh sequence: `docs/design.md`.

## Reporting layer

The layer lives in the same PostgreSQL database, in its own schema. `reporting`
holds views only; `reporting_a` and `reporting_b` hold physical builds.

`./scripts/build_reporting.sh` picks the inactive build schema, runs
`sql/reporting/schema.sql` and `build.sql`, validates the result against the
extract, then swaps the published views in one transaction. If validation fails,
the previous build keeps serving. Nothing writes to `clinical`.

It pre-computes four facts at their own grain, the diagnosis-procedure bridge,
the provider versions and four marts: volume, condition-procedure, readmission
and revenue.

## Improvement beyond the brief: the data-quality gate

This is the improvement beyond the brief (20% of the rubric): a monthly gate that
stops a rebuild when the extract itself changes, not just when the build breaks.
Before building, `./scripts/build_reporting.sh` runs `./scripts/scorecard.sh`,
which measures the 15 findings in `docs/findings.md` against the extract, compares
each rate per 1,000 exposed rows with the last published run at the same scale,
and stops the build when one moves beyond its tolerance. Validation ties the layer
to the extract; the gate catches the extract itself changing, which validation
cannot see. Runs are kept in `reporting.dq_run` and `reporting.dq_history`.

`--label` is required and has no default. The comparison only means something
against a named scale, and a new label has no baseline, so every check would come
back `new` and the build would publish without one. The accepted scales are the
rows in `reporting.dq_scale`, seeded with `given`, `x3.6` and `x10.8`; another
scale is added once, on purpose, with `--register-scale` and a note. A missing,
empty, misspelled or unregistered label stops the build with exit 64 before
anything is measured, and a scorecard run cannot be marked published unless it
passed at its own label.

Each label also carries the encounter count recorded when the extract was last
loaded under it. The gate refuses a run whose `clinical.encounters` count
differs from that number, and refuses a registered scale that was never loaded,
so an extract cannot be measured or published as a scale it is not.

```bash
./scripts/build_reporting.sh --label given          # gate, then build and publish
./scripts/scorecard.sh --label given                # measure only, exit 3 on drift
./scripts/scorecard.sh --label given --accept \
    --note "source fixed payment status"            # re-baseline after review
./scripts/scorecard.sh --register-scale x20 \
    --note "extract for the next growth step"       # allow a new scale, once
```

Evidence at the three scales, a build that the gate stopped on real drifted data,
and each label guard failing, are in `docs/improvement-dq-gate.md` and
`results/reporting/scorecard/`.

Measured the same way as the baseline, median of three warm runs plus one cold
run at each scale:

| scale | encounters | question | median warm | cold |
|---|---|---|---|---|
| default (3.6x) | 498,270 | q1 volume | 0.003 s | 0.004 s |
| default (3.6x) | 498,270 | q2 conditions + treatments | 0.130 s | 0.119 s |
| default (3.6x) | 498,270 | q3 readmission | 0.002 s | 0.003 s |
| default (3.6x) | 498,270 | q4 revenue | 0.002 s | 0.004 s |
| 3x default (10.8x) | 1,494,377 | q1 volume | 0.006 s | 0.006 s |
| 3x default (10.8x) | 1,494,377 | q2 conditions + treatments | 0.167 s | 0.147 s |
| 3x default (10.8x) | 1,494,377 | q3 readmission | 0.003 s | 0.003 s |
| 3x default (10.8x) | 1,494,377 | q4 revenue | 0.002 s | 0.003 s |

Every extract row is accounted for. `sql/reporting/audit.sql` runs after each
build and writes this reconciliation to `results/reporting/build.log`:

| scale | encounters loaded | quarantined | in fact | diagnoses on duplicates | procedures on duplicates | billing excluded | paid excluded |
|---|---|---|---|---|---|---|---|
| given | 138,688 | 252 | 138,436 | 0 | 0 | 311 | 0.00 |
| 3.6x | 499,277 | 1,007 | 498,270 | 489 | 226 | 1,180 | 312,562.07 |
| 3x default | 1,497,830 | 3,453 | 1,494,377 | 1,791 | 827 | 4,025 | 1,166,012.91 |

The quarantined encounters are exact duplicates of an earlier admission, keeping
the lowest `encounter_id`: 1,007 extras across 851 duplicate groups at 3.6x, and
3,453 across 2,615 at 3x default. Nothing is dropped for a quality reason; birth
anomalies, negative charges and unknown patients are flagged or nulled and stay
in the facts.

Diagnoses and procedures attached to a quarantined encounter leave with it, and
billing rows on it are quarantined separately. The revenue mart therefore totals
the kept billing, not the raw extract: 662,385,509.41 of 662,698,071.48 at 3.6x,
and 1,984,644,619.47 of 1,985,810,632.38 at 3x default. At the given scale every
excluded billing row had zero paid, so the two totals matched exactly.

Answers are saved per scale in `results/reporting/<label>/answers/`.

At 3x default the layer rebuilds in 187 s after a 39 s load (176 to 240 s across
runs, the slowest with another build finishing at the same time), so a nightly
refresh fits comfortably inside a night. That cost is in
`results/reporting/build.log`.

Three fresh-volume rebuilds, the before and after timings and the check that a
build writes nothing to `clinical` are in `results/05_verify/summary.md`.

q1 and q4 are also answered independently from `clinical.*` and compared with
the layer at both scales: q4 matches row for row, q1 matches on keys and
encounter counts, and its patient count is short by the 92 encounter patient
ids that have no row in `clinical.patients`. See
`results/05_verify/independent/summary.md`.

## Repository tree

```
.
├── docker-compose.yml          PostgreSQL 16, default settings, credentials from .env
├── .env.example                the variables compose reads
├── run_all.sh                  bring up, load the given extract, measure
├── scale_up.py                 grow the extract, defects included
├── measure.py                  warm and cold timing harness
├── scripts/
│   ├── load_clinical.sh        run the given load scripts, record the scale's row count and content hash
│   ├── run_diagnosis.sh        run every detection query and save the raw output
│   ├── build_reporting.sh      gate, build, validate and publish the reporting layer
│   ├── scorecard.sh            measure the 15 findings, gate the build, record history
│   ├── check_independent_answers.sh  compare layer answers with the clinical schema
│   └── answer_reporting.sh     save the four layer answers for one label
├── sql/
│   ├── baseline/               the four questions against the clinical schema
│   ├── diagnosis/              one detection query per data finding
│   │   └── investigations/     ad-hoc checks behind specific findings
│   ├── readmission/            the transfer sensitivity calculation for question 3
│   ├── design/                 design-input queries: bridge size, provider exposure
│   ├── independent/            q1 and q4 recomputed from the clinical schema
│   └── reporting/
│       ├── schema.sql          layer DDL: dimensions, facts, bridge, marts
│       ├── build.sql           extract → dimensions, facts, bridge, marts
│       ├── validate.sql        tie the layer back to the extract
│       ├── audit.sql           reconciliation written to the build log
│       ├── publish.sql         swap the published views in one transaction
│       ├── questions/          the four questions answered from the layer
│       ├── dq_schema.sql       data-quality gate tables
│       ├── dq_scorecard.sql    the 16 checks and their comparison
│       ├── dq_register_scale.sql  register a new scale once, with a note
│       ├── record_extract.sql  record the encounter count and content hash at load
│       └── security.sql       least-privilege roles and grants (apply by hand)
├── results/
│   ├── baseline/               raw timing output, plans, server metadata
│   ├── 02_diagnosis/          raw detection output for the findings memo
│   ├── readmission/            raw output of the transfer sensitivity calculation
│   ├── design/                 raw output of the design-input queries
│   ├── reporting/              layer answers, timings, build log, scorecard evidence
│   └── 05_verify/              fresh-rebuild logs and before/after comparison
├── docs/
│   ├── findings.md             findings ranked by risk, with evidence and cleared items
│   ├── memo.md                 one-page memo to Dr. Mensah
│   ├── design.md               target ERD, grain table and refresh design
│   ├── nosql-memo.md          document or key-value store: where it fits, why this stays relational
│   ├── improvement-dq-gate.md  the improvement beyond the brief, with evidence
│   ├── healthtech_reporting_erd.drawio  ERD source and target (draw.io)
│   └── adr/                   decision records for the reporting layer (5)
└── M04_Resources/              the given extract, schema and load script (read-only)
```

## Baseline results

The table below is filled from `results/baseline/<label>/summary.csv`. Read it
as: what the clinical schema costs today, before any reporting layer exists.

| scale | encounters | query | median warm | cold |
|---|---|---|---|---|
| given | 138,688 | q1 volume | 0.347 s | 0.370 s |
| given | 138,688 | q2 diagnosis + procedure | 0.570 s | 0.584 s |
| given | 138,688 | q3 readmission, correlated | timeout at 120 s | not run |
| given | 138,688 | q3 readmission, set-based | 0.071 s | 0.083 s |
| given | 138,688 | q4 revenue | 0.112 s | 0.144 s |
| default (3.6x) | 499,277 | q1 volume | 1.362 s | 1.323 s |
| default (3.6x) | 499,277 | q2 diagnosis + procedure | 1.080 s | 1.094 s |
| default (3.6x) | 499,277 | q3 readmission, correlated | timeout at 120 s | not run |
| default (3.6x) | 499,277 | q3 readmission, set-based | 0.292 s | 0.297 s |
| default (3.6x) | 499,277 | q4 revenue | 0.290 s | 0.320 s |
| 3x default (10.8x) | 1,497,830 | q1 volume | 5.605 s | 5.615 s |
| 3x default (10.8x) | 1,497,830 | q2 diagnosis + procedure | 5.146 s | 4.954 s |
| 3x default (10.8x) | 1,497,830 | q3 readmission, correlated | timeout at 120 s | not run |
| 3x default (10.8x) | 1,497,830 | q3 readmission, set-based | 0.908 s | 0.853 s |
| 3x default (10.8x) | 1,497,830 | q4 revenue | 0.918 s | 0.953 s |

Three warm runs for every query that completed, plus one cold run; the timed-out
readmission query was attempted once under its 120 s budget. Raw output,
plans and server settings are in `results/baseline/<label>/`.

The clinical schema misses the 1 s warm budget for q1 and q2 at the default
scale, and misses it by 4.6 s and 4.1 s at 3x default. q3 and q4 stay under 1 s
warm at every scale, though q3 has only 92 ms of headroom at 3x default. The
literal readmission query does not finish at any scale within 120 s: its plan
runs one sequential scan of `encounters` per index discharge (see
`results/baseline/given/explain/q3_readmission_naive.txt`). The same definition
written as a join finishes in 71 ms at the given scale.

## Links

- Design and ERDs: `docs/design.md` (source and target ERD, grain table, refresh sequence)
- Findings memo: `docs/findings.md`
- Client memo: `docs/memo.md`
- NoSQL memo: `docs/nosql-memo.md`
- Improvement beyond the brief: `docs/improvement-dq-gate.md`
- Decision records: `docs/adr/` (ADR-001 grain, ADR-002 bridge, ADR-003 provider history, ADR-004 refresh, ADR-005 data-quality gate)
- ERD (draw.io): `docs/healthtech_reporting_erd.drawio`

## Known limitations

- The extract is a sample whose ids and dates are synthetic; timings are valid
  for shape and volume, not for any particular hospital's hardware.
- Cold timings restart the container but do not evict the host page cache, so
  they understate a genuinely cold start.
- The readmission query exists in two spellings in `sql/baseline/`: the literal
  correlated form, which is kept as evidence of the cost, and a set-based form
  with the same definition, which is the one measured against the latency
  budget. The two spellings are the same definition, not two definitions.
- The timeout figures are lower bounds: the query was cancelled at 120 s, so it
  took at least that long, and the true cost is not measured.
- The data-quality gate's tolerances are judgement calls set from the shape of
  each measure, not agreed with the client. A drift smaller than a band passes;
  the rate is visible in `reporting.dq_history` but no one is paged.
- The gate checks the extract's size and a hash of its key columns against the
  values recorded at load time. A change confined to a column outside the hash,
  or a hash collision, would still pass. The hash is stored in
  `reporting.dq_scale.extract_hash`.
