# Independent answer check (q1 and q4)

The layer's answers are compared with the same question asked of the clinical
schema, not with another layer run. The clinical side reads `clinical.*` only
(`sql/independent/q1_volume.sql`, `sql/independent/q4_revenue.sql`) and carries
just the documented exclusions the extract needs: exact duplicate encounters
keep the lowest `encounter_id`, and for q4 billing sits on those kept
encounters, which leaves out orphans and billing on a quarantined encounter.
q2 and q3 are not compared because their definitions changed by design
(ADR-002, and the Phase 2 readmission decision); q1 and q4 did not.

Run with `scripts/check_independent_answers.sh <label>`; it exits non-zero when
the sorted answers differ and writes `*.diff` next to them.

## Results

Both scales were loaded and built from an empty volume for this check, so the
answers come from a fresh rebuild. The rebuild logs are `x3.6/rebuild.log` and
`x10.8/rebuild.log` in this directory.

| scale | question | rows | result | encounters (layer / clinical) | patients (layer / clinical) |
|---|---|---|---|---|---|
| 3.6x | q1 volume | 864 | differs in one column | 498,270 / 498,270 | 494,718 / 494,813 |
| 3.6x | q4 revenue | 288 | match | paid 662,385,509.41 / 662,385,509.41; charged 954,457,387.03 / 954,457,387.03 | |
| 10.8x | q1 volume | 864 | differs in one column | 1,494,377 / 1,494,377 | 1,483,280 / 1,483,375 |
| 10.8x | q4 revenue | 288 | match | paid 1,984,644,619.47 / 1,984,644,619.47; charged 2,860,367,789.03 / 2,860,367,789.03 | |

Every q1 group key (`specialty_name`, `month`, `visit_type`) and every q1
encounter count is identical at both scales: the only difference is
`patients`, in 88 of 864 rows at 3.6x and 89 of 864 at 10.8x. All six q4
measures match row for row, including the floored outstanding and the
negative-charge and overpayment split.

Artifacts per label: `q1_volume_layer.txt`, `q1_volume_clinical.txt`,
`q4_revenue_layer.txt`, `q4_revenue_clinical.txt` (psql unaligned, pipe
separated), the sorted copies used for the comparison, `result.tsv`, and
`q1_volume.diff` where the answers differ.

## Why the patient counts differ

The clinical answer counts the patient ids on the kept encounters. The layer
counts the patient ids in `fact_encounter`, which come from the join to
`dim_patient`; encounters whose `patient_id` has no row in `clinical.patients`
carry a null there because of the foreign key to `dim_patient`. The extract has
92 such patient ids at both scales (346 encounters at 3.6x, 1,028 at 10.8x),
falling into 95 specialty-month-visit-type groups, so the layer's per-group and
total patient counts are short by that many. Encounter counts are unaffected
because the fact keeps the encounter row.

This is a data gap in the extract (unregistered patient ids) meeting a layer
design choice (only patients in the dimension are counted). The check reports
it rather than hiding it; closing it means either keeping the encounter's
`patient_id` in the fact without requiring a `dim_patient` row, or adding the
missing ids to the dimension with unknown demographics. Both are changes to
the star schema and the layering decision, so they were not made here.
