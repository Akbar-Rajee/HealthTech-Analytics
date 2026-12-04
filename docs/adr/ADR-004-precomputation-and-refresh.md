# ADR-004: Pre-computation and refresh

**Status:** Accepted 2026-12-01 at the Phase 3 checkpoint: nightly full rebuild
into the inactive build schema, then an atomic view swap.

## Context

The layer must answer four questions inside 1 s warm and 3 s cold at three times
the default scale, and it must refresh on a documented schedule that one analyst
can explain. The source is a full snapshot with no `updated_at`, no change log
and no reliable creation date: `billed_at` is the admission date, not a
transaction time. Loading the extract takes about 5 s at 138,688 encounters,
15 s at 499,277 and 39 s at 1,497,830, measured from the given load logs.

The Phase 1 baseline already misses the 1 s warm budget for q1 (1.362 s) and q2
(1.080 s) at the default scale, so views over the clinical schema are not an
option.

## Decision

Two build schemas, `reporting_a` and `reporting_b`, hold the physical tables.
The published schema `reporting` contains views over whichever build is current.

Each refresh is a full rebuild into the inactive build schema: load the extract,
deduplicate and quarantine, normalise ICD-10, build the dimensions, the four
facts, the bridge, the provider history versions and four marts. Then validation
runs: source and layer row counts, quarantine counts, billing reconciliation and
the readmission denominator, which the build recomputes from the fact as 24,921
index stays at the given extract and 269,314 at 1.5 million encounters
(`results/reporting/given/answers/q3_readmission.txt`,
`results/reporting/verify_x10.8/answers/q3_readmission.txt`). Only if every check
passes are the `reporting` views swapped in one transaction. The previous build
is kept for rollback.

Pre-computed objects:

- `mart_volume_monthly`: month, specialty, visit type, encounters, patients.
- `mart_condition_procedure`: condition, procedure, specialty, month, encounters.
- `mart_readmission`: specialty, month, denominator, numerator, rate, exclusion
  counts, with transfers excluded from the index per the Phase 2 decision.
- `mart_revenue_monthly`: month, specialty, paid, adjustments, net.
- `bridge_diagnosis_procedure` and `dim_provider_history`, per ADR-002 and
  ADR-003.

Nothing is aggregated above month and specialty, because department and hospital
cuts are still needed. The proposed operating schedule is nightly at 02:00 local
time, with a manual rerun using the same one command. No scheduler is installed
by this repository: the hospital's scheduler, or an operator, must invoke the
build. Wiring and monitoring that job is a deployment step, and the 02:00 time is
a proposal until it exists there.

## Alternatives considered

**Incremental upsert keyed on an encounter watermark.** Faster at large scale,
but the extract has no reliable timestamp for when a row was created or changed,
so a corrected diagnosis or a late billing row would be missed and a deleted row
would never disappear. It saves about 39 s at the largest scale.

**Truncate and reload in place, inside one transaction.** The simplest possible
refresh, but readers block for the duration of the load, and there is no previous
copy to fall back to if validation fails.

**Materialised views refreshed concurrently over a raw copy.** Still requires
reloading the raw copy, adds a second refresh mechanism, and not every view can
refresh concurrently.

**No pre-computation, views over the facts only.** Keeps one definition of every
number, but repeats the joins on every query and will not hold 1 s at three times
the default scale, where the clinical baseline already takes 5.6 s for q1.

## Consequences

**Good.** Every refresh produces a complete, testable snapshot; readers never
see a half-built layer; a failed validation leaves the previous build serving;
the whole layer can be rebuilt from the extract in about four minutes at the
largest measured scale (39 s load, 177 to 192 s build in
`results/reporting/build.log`);
rollback is a view flip, not a restore.

**Bad.** Two copies of the marts exist during a build; the nightly job needs
monitoring and a failure alarm; a full rebuild re-reads everything even when
little changed; the analyst must know which build is live when investigating.

## Cost if wrong

Low for the swap, moderate for the pre-computation. If the marts are wrong, they
are rebuilt from the facts without touching the extract. If nightly full rebuild
stops fitting the window at a larger scale, only the build step changes; the
two-schema swap still works with an incremental loader behind it.

## What would make us revisit

The source gaining a change log or `updated_at`, the extract outgrowing the
nightly window, or a requirement for near-real-time reporting.
