# Reporting layer: one-page memo

**To:** Dr. Efua Mensah, Director of Clinical Informatics, HealthTech Analytics
**From:** Analytics engagement team
**Date:** 1 December 2026
**Subject:** Four questions answered in under a second, and what the data will not tell you

## What you asked for, and what you have

| Your success criterion | What you have |
|---|---|
| Answers in a leadership meeting | 0.17 s worst question at 1.5 million encounters, against a 1 s budget |
| Clinical database not modified | Reporting reads the clinical extract in its own schema and writes nothing to it: zero writes to any clinical table, measured before and after each build |
| Holds at next year's growth | The same questions measured at 499,000 and 1.5 million encounters |
| A refresh your team can explain | One command, previous version kept; a measured 61 s build at 499,000 encounters, about 4 minutes end to end at 1.5 million (39 s load, 187 s build). The 02:00 nightly run is the proposed schedule: your scheduler or an operator invokes it, and no job is installed yet |
| Provider department history from now on | Every version kept with dates and a confidence label; reports use the version current then |

Before the layer, volume took 1.36 s at the default scale and 5.6 s at 1.5
million, and the literal readmission query ran past two minutes. It now answers
in milliseconds: 5.85% network-wide, 1,458 readmissions from 24,921 eligible
stays (`results/reporting/given/answers/q3_readmission.txt`). Every number
traces to `results/`; the design is in `docs/adr/`.

## What we found

Four of fifteen data problems change a number you would act on:

1. **Payment status contradicts the amounts.** 9,056 rows say paid with nothing
   paid and 9,004 say outstanding but are paid in full, so a status filter shows
   72.5 million of the 183.6 million recorded as paid in the billing data. That
   is an amount in the extract, not confirmed cash received: there is no
   reliable payment date to prove when the money arrived.
2. **The billing date is the admission date.** All 136,301 matched rows bill on
   the day of admission, so "revenue in March" means "patients admitted in March".
3. **Conditions are written two ways.** 37 codes are 20 conditions, and 85.2% of
   primary diagnoses sit on a split code, doubling one condition in a
   most-common list.
4. **The readmission definition has holes.** Transfers, deaths, planned returns
   and unclosed stays move the denominator. The headline counts inpatient stays
   readmitted as inpatients within 30 days of discharge, not every new encounter;
   we exclude transfers from it and publish the inclusive version beside it.

Also counted, not hidden: 252 duplicate encounters, 2,100 duplicate diagnosis
rows, 311 orphan billing rows and 92 patient numbers with no patient record.

## What I recommend next

1. **Approve the layer and switch on the nightly rebuild.** No new spend, one
   command, about 90 seconds at 499,000 encounters for load, gate and build.
2. **Decide how transfers count as readmissions.** One clinical meeting; both
   versions are published, so only the headline changes.
3. **Ask finance for the real payment date.** Their effort, no build cost; until
   then the figure is "revenue by admission month", not cash received.
4. **Fix payment status at source, or agree to ignore it.** Weeks of the source
   team's time; until then money comes from the amounts, which is reliable.
5. **Review duplicates and orphans monthly.** Small effort, and it catches drift
   before it reaches a board paper.

## What I couldn't verify

- **No test suite was in the bundle.** `M04_Resources` carries only the schema,
  load script and CSVs, so coverage rests on the build's own checks and an independent
  recomputation from the clinical tables: revenue matched exactly and volume on
  every encounter count, though patient counts leave out 95 visits with no
  patient record.
- **Whether the 252 duplicate encounters are double entry or two real visits.**
  The extract has no time of day.
- **Whether transfers should count as readmissions.** Your policy call.
- **What the 141 negative charges mean.** They carry payments but no matching
  positive charge, so they may be refunds, corrections or sign errors.
- **How long readmission really takes today.** The brief says an hour; our test
  was cancelled at two minutes, so the true cost is higher and unmeasured.
- **Whether the timings are your hardware.** The extract is a sample with
  synthetic ids and dates, and cold figures are optimistic without a cache clear.
