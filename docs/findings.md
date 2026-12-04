# Data findings: HealthTech clinical extract

What is wrong with the extract, ranked by what it costs Dr. Mensah if nobody
catches it. Each finding has a detection query in `sql/diagnosis/` and raw
output in `results/02_diagnosis/`. The same query, same data, same machine.

Ranking is by risk to the four leadership answers and to the money, not by the
order the problems were found. "High" means a number leadership would act on
comes out wrong. "Medium" means a number moves or a question cannot be answered
for part of the period. "Low" means the four questions are unaffected today but
a nearby question would break.

| # | Finding | Detected by | Evidence | Impact for Dr. Mensah | Risk | Proposed handling |
|---|---|---|---|---|---|---|
| 1 | `payment_status` contradicts the amounts | `16_payment_status_consistency.sql` | 9,056 rows marked `paid` with nothing paid; 9,004 marked `outstanding` but paid in full; 27,108 `written_off` rows carry 36,975,250.27 paid | A revenue report that filters on status shows 72,456,762.18 of the 183,612,932.65 recorded as paid, and puts 36,975,250.27 of paid amount on rows marked written off | High | Ignore status for money; derive paid, part-paid, unpaid from the amounts and show status as a label only |
| 2 | `billed_at` is a copy of `admission_date` | `22_billing_date_identity.sql` | 136,301 of 136,301 matched rows bill on the admission date, none on any other | "Revenue in March" is "encounters admitted in March", not cash received in March. Every month-on-month revenue comparison shifts by the payment lag | High | Report admission-month revenue and label it as such; ask finance for a real payment date before promising cash reporting |
| 3 | The same condition is written two ways | `08_icd10_format.sql`, `26_icd10_split_share.sql` | 37 codes as written are 20 conditions; 17 are split; 85.2% of 137,399 primary diagnoses sit on a split code | The "most common diagnosis and procedure combinations" splits one condition across two rows. C50.911 (7,258) and its dotless twin combine to 7,720, which keeps first place and reorders the rest of the top ten | High | Normalise on load: uppercase, strip dots. No judgement needed |
| 4 | The readmission denominator is contestable | `21_readmission_exposure.sql`, `24_open_stay_recency.sql` | 26,665 usable index discharges of 29,470 inpatient; 450 open stays, 312 of them admitted before the final month and the earliest in 2024-09; 41 negative stays; 1,725 transfers, 1,696 of which fall inside the usable count | The rate moves with each exclusion choice, and a transfer counted as a readmission is a patient sent elsewhere coming back. The penalty is charged per readmission | High | Publish the denominator and every exclusion with the rate; decide whether transfers count |
| 5 | Duplicate encounters and duplicate diagnosis rows | `02_encounter_duplicates.sql`, `03_diagnosis_duplicates.sql`, `25_duplicate_encounter_content.sql` | 252 encounters duplicated exactly (504 rows, so 252 extra); 2,100 duplicate diagnosis groups (4,200 rows, so 2,100 extra); the 504 rows carry 460 diagnoses, 221 procedures and 482,008.23 charged | Volume is overstated by 252 encounters and diagnosis counts by 0.8% (2,100 extra rows), and a duplicated admission can manufacture a readmission | High | Deduplicate on load under a stated rule; keep the removed rows in a quarantine table and publish the count |
| 6 | Negative charges carry positive payments and no offsetting row | `15_billing_signs.sql`, `23_negative_charge_payments.sql` | 141 rows on 140 encounters; charged -297,981.30; paid +210,341.91; none of those encounters has a positive charge row | Netting hides 508,323.21 of movement; per-specialty revenue moves by up to that | Medium | Keep every row, show a gross line and an adjustments line; net only in the total |
| 7 | Paid above charge | `15_billing_signs.sql` | 577 rows, +763,755.79; median 469.31, largest 44,302.32 | Outstanding computed as charge minus paid goes negative, so "still owed" is understated by 764k if summed | Medium | Floor outstanding at zero per row and report overpayment separately |
| 8 | Money and encounters that cannot be attributed | `14_billing_orphans.sql`, `18_reference_gaps.sql` | 311 billing rows (309 encounter keys) with no encounter, 636,177.56 charged and 0 paid; 95 encounter rows (92 patient keys) with no patient; 240 rows (218 provider keys) with no provider | Revenue totals will not reconcile to finance, and 95 visits count toward volume under patients who do not exist | Medium | Count and exclude from specialty revenue; publish the residual as its own line |
| 9 | More than one primary diagnosis on an encounter | `05_primary_diagnosis_multiplicity.sql` | 1,515 encounters with two or more primaries, 1,517 extra rows | Combinations in question 2 pair each procedure with every primary on the encounter, inflating those rows; a "top condition" list overweights them | Medium | Choose one primary by a stated rule (earliest diagnosis, then lowest code) and keep the rest as secondary |
| 10 | 2,806 encounters with no diagnosis and no billing | `06_child_coverage.sql` | 2,806 of 138,688, of which 2,279 outpatient, 270 inpatient, 257 emergency | Question 1 counts them, questions 2 and 4 silently drop them, so the answers do not tie | Medium | Keep them in volume and show an "unbilled, no diagnosis" line rather than hiding the gap |
| 11 | `department_id` exists only from 2025-07 | `12_department_availability.sql` | 57,434 rows blank across the first 10 months; all 81,254 later rows filled | Any department-level answer starts in July 2025. The brief's "Cardiology in March" works only because specialty is filled on every row | Medium | Keep specialty as the headline key; label department views as covering 14 of 24 months |
| 12 | Dates that run backwards | `11_stay_validity.sql`, `09_diagnosis_timing.sql`, `10_procedure_timing.sql` | 180 encounters discharge before admission (41 inpatient, 37 emergency, 102 outpatient); 314 diagnoses and 159 procedures dated after discharge | Length of stay is negative for 180 rows, and episode logic that assumes diagnosis inside the stay breaks on 473 rows | Low | Exclude from length-of-stay and same-episode logic, keep in counts |
| 13 | Patient demographics are not usable as recorded | `19_patient_demographics.sql` | 10 sex spellings including 3,372 blank, 3,403 `U`, 3,375 `1`, 3,337 `2`; 24 births in the future; 70 before 1900; 1,645 registered before birth | Any split by sex or age is wrong. Not needed for the four questions, but it is the next question a director asks | Low | Map to female, male, unknown and quarantine impossible dates of birth |
| 14 | Department and specialty disagree on 2,681 encounters | `12_department_availability.sql` | 2,681 of the 81,254 rows that have a department carry a department whose name is not the encounter's specialty | Department-level attribution and the "denormalised copy" cannot both be right for those rows | Low | Treat specialty as authoritative for reporting; department as physical location |
| 15 | Encounters under providers who have left | `20_provider_activity.sql` | 5,229 encounters under 12 inactive providers; none before the provider's hire date | A provider-level view that filters on active staff loses 5,229 encounters | Low | Report by provider regardless of the active flag |

**Finding 4's denominator does not add up from its parts.** 29,470 - 450 - 41 -
595 - 1,754 = 26,630, but the query returns 26,665, because the exclusion groups
overlap by 35 rows: 8 deaths and 27 planned returns recorded with no discharge
date. The rate must quote 26,665, the count the query returns, not a figure
derived by subtraction.

When the layer is built this number moves, and both figures are right for their
step. 26,665 is every eligible clinical discharge, transfers included. The
published `mart_readmission` reports 24,921 at the given extract and 269,314 at
1.5 million encounters, because it drops the transfers the Phase 2 decision
excludes and the duplicate encounters quarantined at load
(`results/reporting/given/answers/q3_readmission.txt` and
`results/reporting/verify_x10.8/answers/q3_readmission.txt`). The sensitivity
columns carry the inclusive view, 26,615 and 287,636, in the same two files.

## Correction to the Phase 0 profile

Three numbers in the recon profile were wrong, and one pair was right in
different units. The detection output above replaces them.

- **`department_id` starts in 2025-07, not 2026-01.** Phase 0 sampled four
  months and inferred the boundary. The monthly query shows ten months at 100%
  blank and fourteen at 100% filled, with the step at July 2025.
- **Department and specialty disagree on 2,681 encounters, not 7,403.** The
  profile created its own mapping, `101 + (department_id - 201) % 12`, and
  compared against that. Compared by name, as the data supports, 2,681 of 81,254
  rows differ.
- **No provider's department name disagrees with their specialty, not 19.** The
  same invented mapping produced the 19.
- **Orphan counts are both correct.** Phase 0 counted distinct keys: 309 billing
  encounters, 92 patients, 218 providers. The tables hold 311, 95 and 240 rows.
  Findings quote rows and mention keys where the difference matters.

## Looked wrong, isn't

- **Only 37 diagnosis codes and 15 procedure codes.** This is a sample extract.
  The narrow code list is a property of the sample, not corruption.
- **Tema General Hospital has 9 departments while the network has 12
  specialties.** Departments are one row per hospital and specialty: 33 rows for
  12 names across 3 hospitals, and Tema does not run Oncology, Neurology or
  Psychiatry. Structure, not a gap.
- **54,152 encounters have no procedure.** The share is 39.0% of emergency,
  37.2% of inpatient and 39.7% of outpatient. Uniform across visit types, which
  is what a genuine absence looks like, not a missing-data pattern.
- **2,690 deaths and 4,961 planned returns.** Correctly excluded from
  readmission. 595 of the deaths and 1,754 of the planned returns are inpatient
  stays, which is why the inpatient denominator is smaller than the totals.
- **565 blank discharge dates.** 138 of the 450 open inpatient stays were
  admitted in the final month and are still in hospital at the extract date.
  Only the 312 earlier ones are stale, and that is finding 4.
- **175 billing rows dated after discharge.** Every one sits on a negative stay,
  so it is a symptom of finding 12, not a billing problem of its own.
- **One department repeated three times in `departments`.** One row per hospital
  and specialty, with the hospital name repeated as the schema comment says.
- **No foreign keys and no indexes in the clinical schema.** That is the schema
  as extracted and the reason the baseline queries take seconds. A design
  property, not a data defect.
- **Volume swings from 5,286 to 6,055 a month.** Twenty-four present months, no
  gaps and no spikes. The calendar is clean.
- **5,229 encounters under inactive providers.** Staff leave; their past
  encounters stay valid.

## What this means for the four questions

- **Question 1, volume:** sound at specialty level. Duplicate encounters add
  252 rows (504 rows in 252 exact pairs), and 95 visits belong to patients who
  do not exist.
- **Question 2, conditions and treatments:** unusable until codes are
  normalised, because 85.2% of primary diagnoses sit on a split code, and 1,515
  encounters have two primaries.
- **Question 3, readmissions:** computable, but the rate needs its denominator
  and its treatment of transfers published with it.
- **Question 4, revenue:** the amounts are usable and the labels are not. Status
  is unreliable, `billed_at` is the admission date, and 311 billing rows cannot
  be attached to a specialty.

## What I couldn't verify

- Whether `payment_status` is maintained by hand or written by a second system,
  and whether the 37M in "written off" rows is recovered money or mislabelled.
- Whether negative charges are refunds, corrections, or sign errors. They have
  no positive partner row on the encounter, which refunds normally would.
- Whether the 252 duplicate encounters are double entry or two real visits on
  the same day. The data has no time of day, so the two cannot be separated.
- Whether the 1,725 transfers should count as readmissions. That is a clinical
  policy question for Dr. Mensah, not a data question.
- Whether the 312 stale open stays were never closed or are still open. No
  discharge record exists either way.
