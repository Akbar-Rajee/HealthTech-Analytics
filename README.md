# HealthTech Analytics reporting layer

A separate reporting layer over HealthTech's clinical extract: Dr. Efua Mensah's
four leadership questions answer in milliseconds from their own schemas. Reporting
reads the clinical extract and writes nothing to it, measured before and after
every build. PostgreSQL only. Work complete through Phase 8; see `docs/`.

## Prerequisites

- Docker with Compose
- Python 3.11+ (standard library only)
- ~6 GB free disk
- On Windows: Git Bash or WSL, with Docker Desktop running. The commands below are
  Bash syntax; in PowerShell create the env file with
  `Copy-Item .env.example .env` before running the rest from Git Bash.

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

Baseline (clinical schema, warm median, seconds), given / 3.6x / 10.8x
encounters: q1 0.347 / 1.362 / 5.605; q2 0.570 / 1.080 / 5.146; q3 correlated
Times out at 120 s at every scale (kept as evidence); q3 set-based 0.071 / 0.292 /
0.908; q4 0.112 / 0.290 / 0.918. Raw output and plans in `results/baseline/`.

Layer (warm): worst question 0.167 s at 1.5 M encounters (q2, the join); q1 0.006 s,
q3 0.003 s, q4 0.002 s. The q3 headline counts inpatient-to-inpatient readmissions
within 30 days of discharge, not every new encounter; the transfer-inclusive rate is published beside it.
Answers and timings in
`results/reporting/`. Independent recomputation from `clinical.*` matches q1 and q4
row for row (`results/05_verify/independent/`).

## Improvement beyond the brief

Data-quality gate (`scripts/scorecard.sh`, ADR-005): 16 checks over `clinical`,
each a rate per 1,000 exposed rows, compared with the last published run at the
same scale. Blocks the build in ~19 s at 1.5 M encounters before any build work,
and leaves the published views on the previous build. Also guards the label
(`--label` required, registered, matching the recorded encounter count) so a typo
or a mislabelled extract cannot publish a baseline. Evidence and the stopped-build
demo: `docs/improvement-beyond-the-brief.md`.

## Repository tree

```
.
├── scripts/          load, build, scorecard, diagnosis, independent-check helpers
├── sql/
│   ├── baseline/     the four questions against the clinical schema
│   ├── diagnosis/    26 detection queries + investigations/
│   ├── readmission/  transfer sensitivity for question 3
│   ├── design/       bridge size and provider exposure inputs
│   ├── independent/  q1 and q4 recomputed from clinical.*
│   └── reporting/    DDL, build, validate, audit, publish, questions, dq gate
├── docs/             findings, memo, design, nosql-memo, adr/ (5), improvement-beyond-the-brief
├── results/          baseline/, 02_diagnosis/, reporting/, 05_verify/
└── M04_Resources/    given extract, schema, load script (read-only)
```

## Links

- Design and ERDs: `docs/design.md`
- Findings: `docs/findings.md`
- Client memo: `docs/memo.md`
- NoSQL memo: `docs/nosql-memo.md`
- Improvement: `docs/improvement-beyond-the-brief.md`
- ADRs: `docs/adr/`
- ERD: `docs/healthtech_reporting_erd.drawio`

## Known limitations

- Synthetic extract; timings valid for shape and volume, not specific hardware.
- Cold timings optimistic (host page cache not evicted).
- q3 correlated query times out at 120 s (kept as evidence).
- Gate tolerances are judgement calls, not agreed SLAs.
- Test scripts named in the brief were not in the bundle.
```