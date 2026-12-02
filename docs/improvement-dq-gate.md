# Monthly data-quality gate

One command measures the 15 findings in `docs/findings.md` against the extract,
keeps every run as history, and stops the nightly rebuild when a defect rate
moves beyond a stated tolerance. It closes the gap between "the layer matches the
extract" and "the extract is still the extract we signed off".

Built in `sql/reporting/dq_schema.sql`, `sql/reporting/dq_scorecard.sql` and
`scripts/scorecard.sh`, wired into `scripts/build_reporting.sh`. The reasoning is
in `docs/adr/ADR-005-data-quality-gate.md`.

## The gap it closes

`validate.sql` proves every extract row is either in a fact or quarantined. A
faithful copy of a broken extract satisfies that perfectly. Duplicate encounters
show the blind spot: the build quarantines 252 of them at the given extract,
1,007 at 499,277 encounters and 3,453 at 1,497,830, and validation passes at
every scale because both sides of the tie move together. The volume report then
includes the copies and nobody is told.

The same holds for the billing date, the ICD-10 spellings, the readmission
exclusions and the patient references. The build reproduces whatever the source
says, including an upstream regression.

## What it does

1. Measures 16 checks over `clinical` (the 15 findings, with duplicates split
   into encounters and diagnosis rows) and computes each as a rate per 1,000
   exposed rows.
2. Compares each rate with the last run at the same scale whose build was
   published or explicitly accepted. A blocked run never becomes a baseline.
3. Writes the run to `reporting.dq_run` and one row per check to
   `reporting.dq_history`, with the count, the rate, the baseline, the change and
   the tolerance.
4. Exits non-zero when any check moves beyond its tolerance, which stops
   `build_reporting.sh` before the build starts. The published views stay on the
   previous build.

A rate, not a count, because a monthly extract brings more rows. A count that
grows with the extract would fail every month; the rate per 1,000 exposed rows
does not.

| Check | Measure | Tolerance on the rate |
|---|---|---|
| finding_01 | billing rows whose status disagrees with the amounts | 10% |
| finding_02 | billing rows billed on the day of admission | 1% |
| finding_03 | primary diagnoses on a code with more than one spelling | 3% |
| finding_04 | usable inpatient index discharges | 2% |
| finding_05a | exact duplicate encounter rows beyond the first | 20% |
| finding_05b | duplicate diagnosis rows beyond the first | 20% |
| finding_06 | negative charge rows on an encounter with no positive charge | 20% |
| finding_07 | billing rows paid above the charge | 10% |
| finding_08 | billing rows with no encounter | 20% |
| finding_09 | encounters with two or more primary diagnoses | 10% |
| finding_10 | encounters with neither a diagnosis nor a billing row | 5% |
| finding_11 | encounters with no department | 5% |
| finding_12 | encounters discharged before admission | 10% |
| finding_13 | patients with an impossible date of birth | 5% |
| finding_14 | encounters whose department name is not their specialty | 10% |
| finding_15 | encounters under a provider flagged inactive | 5% |

Tight bands sit on the checks where a move changes a published number or a
definition: the billing date, the ICD-10 spellings, the readmission denominator.
Wide bands sit on small integer counts, where one extra row is already a large
percentage.

## Evidence at the three scales

Each scale was loaded, built through `scripts/build_reporting.sh --label <scale>`
and then measured again on the same extract, so the second run has a baseline to
compare against. Raw tables: `results/reporting/scorecard/pass_given.txt`,
`pass_x3.6.txt`, `pass_x10.8.txt`.

| Scale | Encounters | Gate | Build | Checks | Outcome |
|---|---|---|---|---|---|
| given | 138,688 | 6 s | 23 s | 16 of 16 pass | published |
| 3.6x | 499,277 | 9 s | 63 s | 16 of 16 pass | published |
| 10.8x | 1,497,830 | 19 s | 199 s | 16 of 16 pass | published |

The gate adds 6 s to a 23 s refresh at the given extract, 26% of it, and 19 s
to 199 s at 1.5 million encounters, 10%. The counts it watches move with the
data; the rates do not:

| Check | given | 3.6x | 10.8x |
|---|---|---|---|
| duplicate encounters | 252 | 1,007 | 3,453 |
| orphan billing rows | 311 | 933 | 3,110 |
| usable readmission index | 26,665 | 96,151 | 288,332 |
| no diagnosis and no billing | 2,806 | 8,418 | 28,060 |
| rate per 1,000, duplicate encounters | 1.8170 | 2.0169 | 2.3053 |

Every run is one row in `reporting.dq_run` and 16 in `reporting.dq_history`, with
its label, build schema, timestamp and outcome.

## A build that was stopped

The failure path was exercised on real data, not simulated. The 1.5 million
extract was left loaded and the build was asked for the `given` label, which is
the same situation as a source changing under a scale, or an operator loading the
wrong extract:

```
scorecard run 7 at given: drift
finding_05a  duplicate encounters          3,453  2.3053 vs 1.8170  +26.87%  tol 20.00  drift
finding_10   no diagnosis and no billing  28,060 18.7338 vs 20.2325   -7.41%  tol  5.00  drift
2 checks moved beyond tolerance; nothing published
build blocked at given; published views left on the previous build
drift exit code: 3
```

`reporting.fact_encounter` pointed at `reporting_b` before the run and at
`reporting_b` after it (`results/reporting/scorecard/views_before_drift.txt`,
`views_after_drift.txt`), and the run is recorded as blocked, so it cannot become
a baseline. The full output is `results/reporting/scorecard/drift_blocked.txt`.

A fall is flagged on purpose as well as a rise. The duplicate rate rising 27%
means the extract changed; the no-diagnosis rate falling 7% means the same, and a
reviewer should confirm it is a fix rather than a check that stopped matching.

## Worth to Dr. Mensah

- **The monthly review in the memo becomes one command.** "Review duplicates and
  orphans monthly" was a paragraph of instructions; it is now
  `scripts/scorecard.sh`, and the result is a table in the build log with history
  behind it.
- **A source regression is caught in seconds, not after the board paper.** The
  duplicate rate rising 27% blocks the build in about 20 seconds instead of
  publishing volume and readmission numbers that include the copies.
- **The gate is named by finding.** The failure says which of the 15 findings
  moved, by how much, against which baseline, so the call to the source team
  starts with the answer.
- **"Was it always like this?" is a query.** Every published build keeps its 16
  numbers, so a trend question is answered from `reporting.dq_history` rather
  than from re-running 26 detection queries and comparing tables by eye.
- **No new product, no new access.** It reads `clinical` only, in the same
  PostgreSQL database, and adds nothing to the nightly window beyond the seconds
  above.

## What it can't do

- **It detects change, not correctness.** The first run makes whatever the
  extract says the baseline. If a defect was always there, the gate will not
  complain about it; that is what `docs/findings.md` is for.
- **A slow drift under the band accumulates.** A 4% rise a month passes a 5%
  band every month. The history makes the trend visible, but someone has to look
  at it, which is why the memo asks for a monthly review rather than a monthly
  rebuild.
- **The tolerances are judgement calls.** They were set from the shape of each
  measure, not from a service-level agreement with the client, and they should be
  reviewed once the client has run the gate through a few real refreshes.
- **One measure per finding.** A finding with several counts is watched by its
  highest-risk count; the rest stay in `docs/findings.md` and its detection
  queries. Widening the gate to 40 numbers would make it unreadable.
- **Not a substitute for the unprovided test suite.** It is a regression check on
  the data, not the brief's missing tests, which remain listed in the memo under
  what could not be verified.
