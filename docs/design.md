# Reporting layer design

Accepted in Phase 3 and built in Phase 4. Measured results, answers and the
build log are in `results/reporting/`. The five decision records are in
`docs/adr/`.

## What the layer must answer

Four questions, each inside 1 s warm and 3 s cold at three times the default
scale: volume by specialty and month with distinct patients, diagnosis-procedure
combinations, readmission by specialty, and revenue by specialty and month. The
clinical schema is read-only: reporting reads it and writes nothing to it.

## Where the layer lives

One database, two schemas. `clinical` is the given extract and stays as it is.
`reporting` holds the published views. A loader role reads `clinical` and writes
only the build schemas; a reader role can select from `reporting` and nothing
else. The schema boundary is the decision (section 3, Phase 3), and it is
enforced by grants rather than by a second database or server. The document and
key-value alternatives are assessed in `docs/nosql-memo.md`.

## Source shape

The seven transactional tables plus two dimensions. Every child table hangs off
one encounter.

```mermaid
erDiagram
    SPECIALTIES ||--o{ DEPARTMENTS : "names"
    DEPARTMENTS ||--o{ PROVIDERS : "employs"
    SPECIALTIES ||--o{ PROVIDERS : "classifies"
    PATIENTS ||--o{ ENCOUNTERS : "has"
    PROVIDERS ||--o{ ENCOUNTERS : "attends"
    DEPARTMENTS ||--o{ ENCOUNTERS : "hosts"
    SPECIALTIES ||--o{ ENCOUNTERS : "classifies"
    ENCOUNTERS ||--o{ DIAGNOSES : "records"
    ENCOUNTERS ||--o{ PROCEDURES : "performs"
    ENCOUNTERS ||--o{ BILLING : "bills"
```

## Target shape

Four facts at their own grain, six dimensions, one bridge for question 2, and
four marts for the answers leadership pulls up.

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

## What one row means

| Object | One row means | Holds |
|---|---|---|
| `fact_encounter` | one encounter | visit type, dates, length of stay, readmission flags |
| `fact_diagnosis` | one diagnosis on one encounter | raw and normalised ICD-10 code, primary and designated-primary flags |
| `fact_procedure` | one procedure on one encounter | CPT code |
| `fact_billing` | one billing row | charge, paid, payer, status, billed date |
| `bridge_diagnosis_procedure` | one designated primary condition paired with one procedure on the same encounter | the pair count question 2 needs |
| `dim_provider_history` | one provider version | department, specialty, valid dates, confidence |
| `mart_volume_monthly` | one month, specialty and visit type | encounters, distinct patients |
| `mart_condition_procedure` | one condition, procedure, specialty and month | encounter count |
| `mart_readmission` | one specialty and month | denominator, numerator, rate, exclusions |
| `mart_revenue_monthly` | one month and specialty | paid, adjustments, net |

Encounters, diagnoses, procedures and billing rows that fail validation leave the
facts for `quarantine_encounter` and `quarantine_diagnosis`, with a reason, under
the Phase 2 duplicate decision.

## Refresh

A nightly full rebuild into the inactive build schema, validated, then published
by swapping views in one transaction. The previous build stays available for a
rollback. The 02:00 nightly time is the proposed schedule; this repository ships
the command, not the job, so the hospital's scheduler or an operator must invoke
it. Details and alternatives are in ADR-004.

Before the rebuild starts, a data-quality gate measures the 15 findings against
the last accepted run at the same registered scale, refuses an extract whose
encounter count does not match the one recorded when that scale was loaded, and
stops the refresh if a defect rate moves beyond its tolerance, leaving the
published views on the previous build.
It adds 6 s to a 23 s refresh at the given extract and 19 s to 199 s at 1.5
million encounters. See ADR-005 and `docs/improvement-beyond-the-brief.md`.

```mermaid
sequenceDiagram
    participant C as clinical schema (read-only)
    participant B as inactive build schema
    participant V as validation
    participant R as reporting views

    C->>B: full extract, eight tables
    B->>B: deduplicate and quarantine, normalise ICD-10
    B->>B: build dimensions, facts, bridge, provider versions, marts
    B->>V: row counts, billing reconciliation, readmission denominator
    alt every check passes
        V-->>B: pass
        B->>R: swap views in one transaction
    else any check fails
        V-->>B: abort, previous build keeps serving
    end
    Note over R: readers see one complete snapshot, never a partial load
```

## Where the Phase 2 decisions sit

- **Duplicates:** 252 encounters and 2,100 diagnosis rows leave the facts into
  quarantine and are counted in every report's caveat.
- **Readmissions:** transfers are excluded from the index, so the built layer
  publishes 24,921 index stays with 26,615 carried as the sensitivity figure at
  the given extract, and 269,314 with 287,636 at 1.5 million encounters
  (`results/reporting/given/answers/q3_readmission.txt` and
  `results/reporting/verify_x10.8/answers/q3_readmission.txt`). The 26,665 in
  `docs/findings.md` is the Phase 2 count from the clinical tables before the
  transfer exclusion and the duplicate quarantine; it is not the published
  denominator.
- **Revenue:** grouped by admission month and labelled "admission-month
  revenue", because `billed_at` is the admission date.
- **Money:** `paid_amount` is the measure, payment state is derived from the
  amounts, and the 141 negative-charge rows and 577 overpayments sit on an
  adjustments line.
- **Codes:** the 37 raw ICD-10 spellings resolve to 20 conditions before the
  bridge and the marts are built.
