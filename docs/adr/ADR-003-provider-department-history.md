# ADR-003: Provider department history

**Status:** Accepted 2026-12-01 at the Phase 3 checkpoint: versioned from the
first load, first version labelled reconstructed.

## Context

Compliance requires provider department history from now on, built in from the
start, and reports about the past must reflect where a provider was at the time.
The source stores one row per provider with their current `department_id` and
`specialty_id`. There is no change log, no effective date and no `updated_at`:
318 providers, 12 inactive, and 5,229 encounters under providers who have since
left.

The extract cannot prove where a provider worked before it was taken. It does
show the current attribute does not explain the past: 3,649 of the 81,106
encounters that carry a department (4.5%) have a department different from the
provider's current one, 1,397 have a different specialty, and 29 of the 318
providers appear in more than one encounter department. Those differences are
equally consistent with care delivered outside the home department, so they are
evidence that the current record is insufficient, not proof that anyone moved.

## Decision

`dim_provider_history` is a type 2 slowly changing dimension: `provider_key`
(surrogate), `provider_id`, `department_id`, `specialty_id`, `valid_from`,
`valid_to`, `is_current`, `confidence` and `loaded_at`.

The first version for each provider is dated 2024-09-01, the first day of the
extract, and carries `confidence = 'reconstructed'` because it is the current
record applied backwards. Dating it to `hired_at` would claim more history than
the data supports; the earliest hire is 2013-09-25. Each refresh compares the
incoming provider row with the current version and, when department or specialty
changed, closes the current version and opens a new one with
`confidence = 'observed'`.

`fact_encounter.provider_key` is resolved by admission date falling between
`valid_from` and `valid_to`, so a report for a past month uses the version that
was current then.

## How much history is recoverable

Stated plainly, as the brief requires:

- **Before 2024-09-01: none.** The source has no history, so any department
  before the extract existed is lost.
- **During the 24 months covered: none that involves a change.** Each provider
  appears once, with one current department. A move inside the window is
  invisible, and the 3,649 differing encounters cannot tell a move apart from
  care delivered elsewhere. Confidence in past attribution is low.
- **From the first refresh onward: all of it**, at whatever cadence the refresh
  runs. A change between two nightly loads that is reverted before the next load
  would still be missed, which is the limit of snapshot-based tracking.

## Alternatives considered

**Type 1, current attributes only.** Simplest and matches the source, but it
fails the compliance requirement and makes every past report silently wrong the
first time a provider moves.

**Infer history from encounter departments.** `encounters.department_id` is
where care happened, not the provider's home department, and it is blank for
57,434 encounters before 2025-07. Inferring moves from it would invent history,
which is worse than admitting the gap.

**Append a snapshot each refresh, no initial version.** Honest going forward, but
encounters before the first snapshot would have no provider row to join, or
would silently take today's attributes anyway.

## Consequences

**Good.** Compliance is satisfied from the first load; changes are captured from
then on; the reconstruction is labelled so a reviewer can see which rows are
observed and which are assumed; facts resolve to a version by date.

**Bad.** The initial version covers the whole extract window with one set of
attributes, so any real move inside it is lost; the table will hold 318 rows
today and grow only when a change is observed; a reader must understand that
`confidence` qualifies the attribution.

## Cost if wrong

Low in data terms, high in honesty terms. If compliance needs department at time
before 2024-09, the correct answer is "not recoverable", and the layer says so
rather than fabricating it. If the initial version is dated wrongly, it is one
column to change and a rebuild.

## What would make us revisit

The source gaining effective dates or a change log, or compliance accepting a
snapshot-only record that starts at the first load.
