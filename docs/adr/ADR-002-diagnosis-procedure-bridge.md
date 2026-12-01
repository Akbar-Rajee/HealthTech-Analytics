# ADR-002: Diagnosis-procedure bridge

**Status:** Accepted 2026-12-01 at the Phase 3 checkpoint: one designated
primary, materialised at refresh.

## Context

Question 2 asks which conditions and treatments go together. 84,536 encounters
have both a primary diagnosis and a procedure. Procedure rows on encounters with
a primary total 126,377. Pairing every primary with every procedure on the same
encounter gives 127,726 rows, because 1,515 encounters carry more than one
primary (finding 9, 1,517 extra primary rows). The extra rows land on conditions
whose encounters happen to have two primaries, so a naive pair count overweights
them.

The codes also need normalising first: 37 codes as written are 20 conditions,
and 85.2% of the 137,399 primary diagnoses sit on a split code (finding 3). A
bridge built on raw codes splits one condition across two rows and changes the
ranking.

## Decision

Materialise `bridge_diagnosis_procedure` at one row per encounter, designated
primary diagnosis and procedure: 126,377 rows at the given scale. It is built
during refresh, keeps `encounter_id`, the raw code and the normalised code, and
carries the specialty and month keys.

The designated primary is chosen by a stated rule: earliest `diagnosed_at`, then
lowest normalised code. The other primaries stay in `fact_diagnosis` with
`is_primary = true` and `is_designated_primary = false`, so a clinical reviewer
can see what was set aside. Secondary diagnoses are not paired: question 2 asks
about the primary condition, and pairing all 118,213 secondary rows would answer
a different question.

`mart_condition_procedure` aggregates the bridge to condition, procedure,
specialty and month for the report.

## Alternatives considered

**A pair view computed at query time.** Always consistent with the facts and no
extra storage, but it rebuilds a 126,377-row join on every request and leaves no
stable row set to audit. At this size it would still fit the budget; it loses on
auditability, not speed.

**Pair every primary with every procedure.** 127,726 rows, 1,349 more than the
rule above. Simpler to explain, but it counts the same procedure twice for an
encounter with two primaries and pushes those conditions up the ranking.

**Precompute only the counts (condition, procedure, month, count).** Smallest
and fastest, but it cannot be re-cut by hospital or department later, and it
cannot show an example encounter when someone asks why a pair ranks where it
does.

**Pair secondary diagnoses as well.** Answers a different question and multiplies
the bridge by the secondary rows; rejected as out of scope.

## Consequences

**Good.** Pair counts are defensible, the 1,515 multi-primary encounters are
resolved by a documented rule rather than an arbitrary first row, every pair
traces back to an encounter, and the 1,349-row inflation of the cartesian form is
avoided.

**Bad.** One rule decides 1,515 encounters; the bridge is a second place where
diagnosis codes exist, so normalisation has to run before it is built; rebuilding
is required when the rule changes.

## Cost if wrong

Moderate and reversible. If clinical review says the earliest diagnosis is the
wrong primary, the bridge is rebuilt from `fact_diagnosis` with a different rule;
no source data changes and no measure is lost. If secondary diagnoses turn out
to matter, the bridge gains rows but the existing ones stay valid.

## What would make us revisit

Dr. Mensah's team preferring a different primary rule, or question 2 growing to
include secondary conditions or procedure sequences.
