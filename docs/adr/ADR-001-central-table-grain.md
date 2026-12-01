# ADR-001: Grain of the central table

**Status:** Accepted 2026-12-01 at the Phase 3 checkpoint: one row per encounter,
with diagnoses, procedures and billing in their own facts.

## Context

The layer answers four questions from one extract: volume by specialty and month
with distinct patients, diagnosis-procedure combinations, readmission by
specialty, and revenue by specialty and month. The source repeats at four
grains: 138,688 encounters, 255,612 diagnoses, 126,377 procedures and 136,612
billing rows, with 421 encounters carrying two billing rows. 2,806 encounters
have no diagnosis and no billing row, and 54,152 have no procedure.

The grain is not cosmetic. Any table that repeats one encounter across its
diagnoses or procedures multiplies revenue and patient counts by the number of
children. Question 4 would be wrong in a way nobody notices until finance
reconciles it.

## Decision

One row of `fact_encounter` is one encounter, and it holds only what is true
once per encounter: encounter id, patient key, provider key resolved as of the
admission date, specialty key, department key, admission and discharge date
keys, visit type, admission source, discharge disposition, length of stay, and
the readmission flags computed at build.

Anything that can repeat lives in its own fact at its own grain:

- `fact_diagnosis`: one row per encounter and diagnosis, with `is_primary` and
  the designated-primary flag from ADR-002.
- `fact_procedure`: one row per encounter and procedure.
- `fact_billing`: one row per billing row, because 421 encounters have two.

Dimensions are `dim_patient`, `dim_provider_history` (ADR-003), `dim_specialty`,
`dim_department` (with hospital), `dim_date` and `dim_condition` (the 20
normalised conditions). Every measure has exactly one home.

## Alternatives considered

**One wide encounter table with diagnosis and procedure arrays (jsonb).** One
table read for question 2, but pair counting becomes an unnest, the planner has
no column statistics inside the arrays, and the arrays are duplicated on every
row.

**One table at encounter × diagnosis × procedure.** Question 2 becomes a plain
group-by, but an encounter with two diagnoses and two procedures appears four
times. Revenue summed from that table is multiplied by four for those rows, and
the 2,806 encounters with no diagnosis disappear from volume entirely.

**One wide table with fixed columns (`primary_dx`, `proc_1` to `proc_3`).**
Fast pairs, but it discards secondary diagnoses, hard-codes a maximum procedure
count, and still duplicates the encounter row.

## Consequences

**Good.** Sums and counts are correct by construction; distinct patients is a
count over one row per encounter; the inflation question 2 creates is confined
to the bridge, where it is measured and documented; the readmission query
self-joins one fact on patient and date.

**Bad.** Question 2 needs a join; four facts and six dimensions need testing and
documenting; a reader has to know which fact holds which measure.

## Cost if wrong

Low. If a single wide table is preferred for readability, it can be published as
a view over these facts without moving data. If the cartesian design is chosen
instead, revenue has to be recomputed from billing in every report and is
silently inflated when someone forgets.

## What would make us revisit

A requirement to scan the layer as one table at a scale where the joins no
longer fit the latency budget, or a source that starts delivering one row per
event rather than one row per encounter.
