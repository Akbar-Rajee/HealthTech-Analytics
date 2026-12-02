# HealthTech Analytics reporting layer

A separate reporting layer over HealthTech's clinical extract: Dr. Efua Mensah's
four leadership questions answer in milliseconds without touching the clinical
database. PostgreSQL only. Work complete through Phase 8; see `docs/`.

## Prerequisites

- Docker with Compose
- Python 3.11+ (standard library only)
- ~6 GB free disk

## Quick start

```bash
cp .env.example .env          # then change POSTGRES_PASSWORD
docker compose up -d --wait
./scripts/load_clinical.sh --label given M04_Resources
./scripts/build_reporting.sh --label given
./scripts/answer_reporting.sh given
python measure.py --label given --warm 3
./scripts/run_diagnosis.sh
```

`./run_all.sh` runs load, build and measurement. DB on `127.0.0.1:5433`;
credentials from `.env` (never committed).

## Commands

- Scale the extract: `python scale_up.py --factor 3.6`
- Measure the layer: `python measure.py --queries sql/reporting/questions --out results/reporting --label given --warm 3`
- Gate only: `./scripts/scorecard.sh --label given`
- Re-baseline: `./scripts/scorecard.sh --label given --accept --note "..."`
- Register a scale: `./scripts/scorecard.sh --register-scale x20 --note "..."`
- Independent check: `./scripts/check_independent_answers.sh x10.8`

## Results

Baseline (clinical schema, warm median, seconds): q1 0.347 / 1.362 / 5.605,
q2 0.570 / 1.080 / 5.146, q3 correlated times out at 120 s, q3 set-based
0.071 / 0.292 / 0.908, q4 0.112 / 0.290 / 0.918 at given / 3.6x / 10.8x.

Layer (warm): worst question 0.167 s at 1.5 M encounters. Full tables and raw
output in `results/`.

## Improvement beyond the brief

Data-quality gate (`scripts/scorecard.sh`, ADR-005): 16 checks, rate per 1,000
rows, blocks the build on drift. Evidence: `docs/improvement-dq-gate.md`.

## Repository map

```
scripts/   load, build, scorecard, diagnosis, independent-check helpers
sql/       baseline/, diagnosis/, readmission/, design/, independent/, reporting/
docs/      findings.md, memo.md, design.md, nosql-memo.md, adr/ (5), improvement-dq-gate.md
results/   baseline/, 02_diagnosis/, reporting/, 05_verify/
M04_Resources/   given extract, schema, load script (read-only)
```

## Links

- Design and ERDs: `docs/design.md`
- Findings: `docs/findings.md`
- Client memo: `docs/memo.md`
- NoSQL memo: `docs/nosql-memo.md`
- Improvement: `docs/improvement-dq-gate.md`
- ADRs: `docs/adr/`
- ERD: `docs/healthtech_reporting_erd.drawio`

## Known limitations

- Synthetic extract; timings valid for shape and volume, not specific hardware.
- Cold timings optimistic (host page cache not evicted).
- q3 correlated query times out at 120 s (kept as evidence).
- Gate tolerances are judgement calls, not agreed SLAs.
- Test scripts named in the brief were not in the bundle.
```