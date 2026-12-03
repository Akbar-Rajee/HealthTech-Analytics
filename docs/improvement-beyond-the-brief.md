# Improvement beyond the brief: the monthly data-quality gate

One command measures the 15 findings in `docs/findings.md` against the extract,
keeps every run as history, and stops the nightly rebuild when a defect rate
moves beyond a stated tolerance. It closes the gap between "the layer matches the
extract" and "the extract is still the extract we signed off". The memo's fifth
recommendation, to review duplicates and orphans monthly, had no mechanism behind
it; this is that mechanism.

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

```bash
./scripts/scorecard.sh --label given         # measure only; exit 3 on drift, 64 on a bad label
./scripts/build_reporting.sh --label given   # gate first, then build; the build never starts on drift
```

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

That run predates the extract-size check. Today the same mislabelling is refused
before anything is measured, with exit 64, as the next section shows.

A fall is flagged on purpose as well as a rise. The duplicate rate rising 27%
means the extract changed; the no-diagnosis rate falling 7% means the same, and a
reviewer should confirm it is a fix rather than a check that stopped matching.

## A label cannot skip the comparison

The gate compares with the last published run at the same scale, so a run under a
label with no history has nothing to compare against. The first version of
`scorecard.sh` defaulted `--label` to `default`: a build started without the flag
measured sixteen `new` checks, published, and became the baseline for a scale
nobody had loaded. A misspelling did the same under a fresh name.

Three changes close it:

- `--label` is required, with no default, in `build_reporting.sh` and
  `scorecard.sh`.
- The label must be a row in `reporting.dq_scale`. The three measured scales are
  seeded; a fourth is added once, with `--register-scale` and a note. Anything
  else is refused before the extract is scanned, so a typo cannot create a
  baseline.
- `scorecard.sh --mark-published` updates only a run that passed, is still
  pending, and belongs to the label it is given. A blocked run cannot be promoted
  to a baseline by a wrong id or a stale one.

| Command | Exit | What happens |
|---|---|---|
| `scripts/build_reporting.sh` | 64 | `--label is required`, before any query |
| `scripts/build_reporting.sh --label ""` | 64 | same |
| `scripts/build_reporting.sh --label givn` | 64 | `scale 'givn' is not registered` |
| `scripts/build_reporting.sh --label x11` | 64 | same, with the register hint |
| `scripts/scorecard.sh --label given --accept` | 64 | `--accept needs --note` |
| `scripts/scorecard.sh --mark-published 7 --label given` | 1 | a blocked run stays unpublished |
| `scripts/scorecard.sh --mark-published 6 --label given` | 1 | a run at another scale stays unpublished |

Raw output for all seven, with the published view and the run count checked
before and after: `results/reporting/scorecard/label_guard.txt`. The failed paths
measured nothing and left the run table at eight rows, on `reporting_b`. A gate
run at a registered scale after them still passes, sixteen of sixteen.

A full build then ran through the hardened path at `x10.8`: gate 16 of 16, `built
reporting_a in 176 s`, run 10 marked published, and `reporting.fact_encounter`
moved to `reporting_a` (`results/reporting/scorecard/build_x10.8_after_hardening.txt`).

`sql/reporting/dq_scorecard.sql` repeats the registry check, so a direct `psql`
call cannot measure an unregistered scale either. That check reads the label
through a transaction-local setting, because psql does not substitute `:'label'`
inside a dollar-quoted block, and an earlier attempt with a temporary table failed
with `constraints on temporary tables may reference only temporary tables`.

That left the label trusted: the gate proved the label was a scale, not that the
extract was the one that scale was created for. The section below closes that.

## The extract must match its label

A label alone says what someone believes was loaded. Nothing recorded what was
loaded, so a 1.5 million-row extract measured as `given` produced the drift block
above and the gate could not tell a mislabelled extract from a source that had
changed.

`scripts/load_clinical.sh` now requires `--label`, refuses a label that is not
registered, and writes the encounter count it just loaded into
`reporting.dq_scale.expected_encounters` with the time. The gate refuses a run in
two cases, before it measures anything:

- the label has no recorded load, so there is no extract the gate can vouch for;
- `clinical.encounters` does not match the recorded count.

Both exit 64, the code for an operator mistake rather than data drift, and
`dq_scorecard.sql` repeats both checks so a direct `psql` call is refused too.

| Scale | Recorded encounters | Loaded from |
|---|---|---|
| given | 138,688 | M04_Resources |
| x3.6 | 499,277 | data/scaled/x3.6 |
| x10.8 | 1,497,830 | data/scaled/x10.8 |
| x20 | none | never loaded |

Evidence, all in `results/reporting/scorecard/extract_guard.txt`:

- Load with no label, and load with an unregistered label (`givn`): exit 64,
before the load.
- Gate at `x3.6` while the given extract was loaded: `no load recorded`, exit 64.
- Gate at `x20`: the same, because registering a scale does not load it.
- Gate at `x10.8` while the given extract was loaded: `the extract holds 138688
encounters but 'x10.8' was loaded with 1497830`, exit 64. The run table stayed at
13 rows, so a refused run leaves no measurement behind.
- Gate at `given`, `x3.6` and `x10.8` with the matching extract loaded: 16 of 16
pass each time (runs 11, 12 and 13).
- A full build at `x10.8` through the guarded path: 16 of 16, `built reporting_a
in 240 s`, run 15 published (`build_x10.8_extract_guard.txt`). The 240 s
overlapped the tail of the previous build's audit; the uncontended rebuilds in
`results/reporting/build.log` are 176 to 205 s.

The count proves the extract is the size the label names; the hash proves its key
rows are the ones that were loaded. A change confined to a column outside the
hash (patient demographics, for example) or a hash collision would still pass, and
that is the residual. What it closes is the case behind the blocked build: an
extract loaded at one scale can no longer be measured or published as another.

## Is the scale registry redundant?

As a security control, mostly yes. As an inventory, no.

Three rules already carry the weight: `--label` has no default, a run with no
baseline is not a pass, and `--mark-published` promotes only a pending pass. The
registry is a fourth refusal, but the simpler design reaches the same place:
drop `dq_scale`, and make a label with no baseline exit non-zero unless
`--accept --note` is supplied. Under either design a person has to write down why
a new baseline is trustworthy before anything is compared against it. The
registry therefore adds no protection the baseline rule cannot, and it costs a
table, a command and a second way to create a baseline (register, then measure)
where the alternative has one.

What it does buy is speed and a sentence: a typo is refused before the extract is
scanned, which is 19 s at 1.5 million encounters, and the message says what to do
next instead of only that the run failed.

The two designs are only equivalent if the note is required on both paths. It was
not. `--register-scale` accepted an empty note even though ADR-005 and the README
said a scale is registered with one, so `--register-scale givn` followed by
`--label givn` would have created and published a baseline with nothing written
down. The script now refuses it with exit 64, like `--accept`; the evidence is
`results/reporting/scorecard/register_guard.txt`.

The row for `x20` is the other thing to know about this table: it was registered
with a note but has never been loaded, so `dq_scale` records intent, not state. It
cannot tell whether the extract in the database is really 20x, any more than a
label can. The per-label row count in ADR-005's revisit trigger is what would
make it state.

Recommendation: keep it as it is and build nothing more on it. If one rule is
worth more than the 19 s and the hint, drop `dq_scale` and `--register-scale` and
make "no baseline" a refusal unless `--accept --note` is passed. No fact, mart or
published view depends on the table, so that change is minutes either way.

## Worth to Dr. Mensah

- **The monthly review in the memo becomes one command.** "Review duplicates and
  orphans monthly" was a paragraph of instructions, backed by the 26 detection
  queries in `sql/diagnosis/` and 15 comparisons made by hand. It is now
  `scripts/scorecard.sh`, and the result is one table in the build log with
  history behind it.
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
- **A typo cannot switch the check off.** A build without a scale, or with a
  misspelled one, stops with exit 64 instead of publishing against an empty
  baseline. The scales that exist are a table, not a convention.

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

## What I couldn't verify

- Whether the tolerances match Dr. Mensah's tolerance for change. They are
  judgement calls from the shape of each measure, and no one at HealthTech has
  run the gate through a real monthly refresh yet.
- That a real source regression would arrive inside these bands. The drift here
  was produced by loading a larger extract under one label; a slow upstream
  regression over several months has not been observed.
- That the monthly review the history supports is someone's job. The gate stops a
  build; it does not page anyone.
- Anything about the test suite the brief mentions and the bundle did not
  include. The gate is not that suite.
