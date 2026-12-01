# Reporting layer: one-page memo

**To:** Dr. Efua Mensah, Director of Clinical Informatics, HealthTech Analytics
**From:** Analytics engagement team
**Date:** 1 December 2026
**Subject:** Four leadership questions answered in under a second, and what the data will not tell you

## What you asked for, and what you have

| Your success criterion | What you have |
|---|---|
| Answers in a leadership meeting | Worst question 0.17 s at 1.5 million encounters, against a 1 s budget |
| Clinical database never touched | Zero writes to any clinical table during a build, measured before and after |
| Holds at next year's growth | Same four questions measured at 499,000 and 1.5 million encounters |
| A refresh your team can explain | Nightly rebuild at 02:00, one command, previous version kept for rollback; 61 s to rebuild at production size, about 4 minutes including the load at 1.5 million |
| Provider department history from now on | Every provider version kept with dates and a confidence label; reports use the version current at the time |

Before the layer, volume took 1.36 s at the default scale and 5.6 s at 1.5
million encounters, and the literal readmission query was still running after
two minutes. It now answers in milliseconds: 5.85% network-wide, 1,458
readmissions from 24,921 eligible stays. Every number here traces to raw output
under `results/`; the design is in `docs/adr/`.

## What we found

Fifteen data problems, ranked by cost. Four change a number you would act on:

1. **Payment status contradicts the amounts.** 9,056 rows say paid with nothing
   paid and 9,004 say outstanding but are paid in full, so filtering on status
   reports 72.5 million collected instead of 183.6 million.
2. **The billing date is the admission date.** All 136,301 matched rows bill on
   the day of admission, so "revenue in March" means "patients admitted in
   March".
3. **Conditions are written two ways.** 37 diagnosis codes are 20 conditions,
   and 85.2% of primary diagnoses sit on a split code, which doubles one
   condition in a most-common list.
4. **The readmission definition has holes.** Transfers, deaths, planned returns
   and unclosed stays move the denominator. We exclude transfers from the
   headline and publish the inclusive version beside it.

In the given extract, also counted rather than hidden: 252 duplicate
encounters, 2,100 duplicate diagnosis rows, 311 billing rows attached to no
encounter, and 92 patient numbers with no patient record.

## What I recommend next

1. **Approve the layer and switch on the nightly rebuild.** No new spend, one
   command, about two minutes at production size.
2. **Decide how transfers count as readmissions.** One clinical meeting; the
   layer already shows both versions, so only the headline changes.
3. **Ask finance for the real payment date.** Their effort, no build cost.
   Until then the figure is "revenue by admission month", not cash received.
4. **Fix payment status at source, or agree to ignore it.** Weeks of the source
   team's time; until then money is derived from the amounts, which is reliable.
5. **Review duplicates and orphans monthly.** Small effort, and it catches a
   slow drift before it reaches a board paper.

## What I couldn't verify

- **The test scripts named in the brief were not in the bundle.** There is no
  provided suite, so coverage rests on the build's own checks and an
  independent recomputation from the clinical tables. That recomputation
  matched revenue exactly and volume on every encounter count, but the layer's
  patient counts leave out 95 visits whose patient record is missing.
- **Whether the 252 duplicate encounters are double entry or two real visits.**
  The extract has no time of day.
- **Whether transfers should count as readmissions.** Your policy call.
- **What the 141 negative charges mean.** They carry payments but no matching
  positive charge, so they may be refunds, corrections or sign errors.
- **How long readmission really takes today.** The brief says an hour; our test
  was cancelled at two minutes, so the true cost is higher and unmeasured.
- **Whether the timings are your hardware.** The extract is a sample with
  synthetic ids and dates, and cold figures are optimistic because the
  operating system cache was not cleared.
