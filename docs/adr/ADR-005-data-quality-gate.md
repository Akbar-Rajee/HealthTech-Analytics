# ADR-005: A data-quality gate in front of the build

**Status:** Accepted 2026-12-02, Phase 7 improvement.

## Context

`validate.sql` proves the layer ties back to the extract: every encounter,
diagnosis, procedure and billing row is either in a fact or accounted for in a
quarantine table, and the readmission denominator recomputes. That catches a
broken build. It cannot catch a broken *source*, because a broken source that is
copied faithfully still ties back.

The two checks that share the same blind spot are the ones with the most
operational cost. A duplicate encounter changes the number of rows in the source
and in the quarantine table by the same amount, so the tie still holds and the
volume report silently includes the copy. The same is true of the ICD-10
spellings, the billing-date identity and the readmission exclusions: the build
reproduces whatever the extract says, including a regression introduced by an
upstream change. Dr. Mensah's fifth recommendation in the memo is to review
duplicates and orphans monthly, and until now that review was a paragraph of
instructions, not a command.

## Decision

A scorecard measures the 15 findings in `docs/findings.md` on every build, stores
each run in `reporting.dq_run` and `reporting.dq_history`, and refuses to publish
when a measure moves beyond its stated tolerance.

- **What is measured.** `reporting.dq_check` returns one row per finding: the
  defect count, the rows exposed to it, the rate per 1,000 exposed rows, and the
  tolerance. It reads `clinical` only, so it describes the extract, not the
  build.
- **What is compared.** The last run at the same scale whose build was published
  or explicitly accepted. A blocked run can never become its own baseline.
- **Why a rate, not a count.** A monthly extract brings more rows. A count that
  grows with the extract would cry wolf every month; the rate per 1,000 exposed
  rows does not. Tolerances are a percentage change in that rate, set per
  finding: 1% on the billing-date identity and 2% on the readmission
  denominator, where a move changes a published number; 20% on small integer
  counts such as unpaired negative charges, where one extra row is already 5%.
- **Which scales exist.** `--label` is required, and must be a row in
  `reporting.dq_scale`, seeded with `given`, `x3.6` and `x10.8`; a new scale is
  registered once with a note. An unregistered label has no history, so every
  check would read `new` and the run would publish with nothing to compare it to.
  `--mark-published` likewise refuses a run that did not pass, or that belongs to
  another scale.
- **Which extract.** Each scale records the encounter count the loader measured
  when it was last loaded. A run is refused when the live extract does not match
  that count, or when the scale has no recorded load, so a 1.5 million-row
  extract cannot be measured as `given` even though the label is registered.
- **When it runs.** First, before the build. The scorecard takes seconds where
  the build takes minutes at 1.5 million encounters, so a drifting extract fails
  before any work is done and the published views are never touched.
- **What a failure does.** Writes the run as `blocked`, exits non-zero, and
  leaves `reporting` on the previous build. `build_reporting.sh` stops there.
- **Re-baselining.** `--accept` records the current run as the new baseline with
  its delta preserved, for the case where the source genuinely changed and the
  new value is correct. It is a deliberate, logged act, not a silence.

## Alternatives considered

**Extend `validate.sql`.** Cheapest, and wrong: validation compares the layer
with the extract it was built from, so it is structurally blind to the extract
changing. The scorecard has to remember a previous state, which means a table.

**Hard-code the expected counts from this extract.** It would fail the moment
the client loads a new month, and the reviewer would switch it off in a week. The
rate and tolerance exist to survive normal growth.

**Gate on the answer files (`results/reporting/*/answers`).** They are a
by-product of a build, not a measurement of the source, and comparing text
output across scales makes a poor signal: a formatting change reads as drift.

**Track every finding's every sub-count.** 40-odd numbers is a report nobody
reads. One headline measure per finding keeps the gate legible; the detail stays
in `docs/findings.md` and its detection queries.

## Consequences

**Good.** A source regression is caught in seconds, named by finding, and
recorded with its before and after rate. The monthly review in the memo becomes
one command with a history. Every published build carries evidence of the data
it was built from.

**Bad.** Sixteen checks over the extract cost time before every build, seconds at
the given extract and about fifteen at 1.5 million encounters. Every load now has
to name its scale, and a scale loaded before this rule carries no count until it
is loaded again. Tolerances are
judgement calls and need review as the client's data matures. A genuinely
intended change in the source will block a build until someone runs `--accept`,
which is friction by design but still friction.

## Cost if wrong

Low. The gate is additive and reads nothing outside `clinical`. If a tolerance
is too tight, the fix is one number in `reporting.dq_check` and an `--accept`
run; if the whole idea is wrong, delete the call from `build_reporting.sh` and
the layer builds as before. No fact table, mart or published view depends on it.

## What would make us revisit

The source gaining a change log, in which case the gate could compare only the
new rows instead of the whole extract. Two extracts with the same row count and
one label, which the recorded count cannot tell apart and a content hash could.
Tolerances drifting into permanent
`--accept` use, which would mean the gate is measuring the wrong thing. A
finding being fixed at source, at which point its check should move to a
zero-tolerance assertion rather than a band.
