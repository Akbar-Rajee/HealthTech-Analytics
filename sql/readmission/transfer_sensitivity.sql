-- Decision 2 impact: how much excluding transfer discharges as index stays
-- moves the readmission rate.
--
-- The definition matches sql/baseline/q3_readmission_set_based.sql: an index
-- stay is an inpatient discharge that ended alive and was not planned, and a
-- readmission is any later inpatient admission within 30 days, day 30 included.
-- Unlike the baseline query, the index set also drops open and negative stays,
-- matching the 26,665 usable count in docs/findings.md, so the sensitivity
-- figure here is the denominator Dr. Mensah was given.
WITH index_stays AS (
    SELECT
        e.encounter_id,
        e.patient_id,
        e.specialty_id,
        e.discharge_date,
        e.discharge_disposition
    FROM clinical.encounters AS e
    WHERE e.visit_type = 'inpatient'
      AND e.discharge_date IS NOT NULL
      AND e.discharge_date >= e.admission_date
      AND e.discharge_disposition NOT IN ('expired', 'planned_readmission')
),
readmitted AS (
    SELECT i.encounter_id
    FROM index_stays AS i
    JOIN clinical.encounters AS r
        ON r.patient_id = i.patient_id
       AND r.visit_type = 'inpatient'
       AND r.encounter_id <> i.encounter_id
       AND r.admission_date > i.discharge_date
       AND r.admission_date <= i.discharge_date + 30
    GROUP BY i.encounter_id
)
SELECT
    count(*) FILTER (WHERE i.discharge_disposition <> 'transferred') AS denom_primary,
    count(rm.encounter_id) FILTER (WHERE i.discharge_disposition <> 'transferred') AS readmits_primary,
    round(100.0 * count(rm.encounter_id) FILTER (WHERE i.discharge_disposition <> 'transferred')
          / nullif(count(*) FILTER (WHERE i.discharge_disposition <> 'transferred'), 0), 2) AS rate_primary_pct,
    count(*) AS denom_sensitivity,
    count(rm.encounter_id) AS readmits_sensitivity,
    round(100.0 * count(rm.encounter_id) / nullif(count(*), 0), 2) AS rate_sensitivity_pct,
    count(*) FILTER (WHERE i.discharge_disposition = 'transferred') AS transfer_index_stays,
    count(rm.encounter_id) FILTER (WHERE i.discharge_disposition = 'transferred') AS transfer_readmits
FROM index_stays AS i
LEFT JOIN readmitted AS rm
    ON rm.encounter_id = i.encounter_id;

-- The same two rates per specialty, so the effect is visible where it is
-- concentrated rather than only in the network total.
WITH index_stays AS (
    SELECT
        e.encounter_id,
        e.patient_id,
        e.specialty_id,
        e.discharge_date,
        e.discharge_disposition
    FROM clinical.encounters AS e
    WHERE e.visit_type = 'inpatient'
      AND e.discharge_date IS NOT NULL
      AND e.discharge_date >= e.admission_date
      AND e.discharge_disposition NOT IN ('expired', 'planned_readmission')
),
readmitted AS (
    SELECT i.encounter_id
    FROM index_stays AS i
    JOIN clinical.encounters AS r
        ON r.patient_id = i.patient_id
       AND r.visit_type = 'inpatient'
       AND r.encounter_id <> i.encounter_id
       AND r.admission_date > i.discharge_date
       AND r.admission_date <= i.discharge_date + 30
    GROUP BY i.encounter_id
),
per_specialty AS (
    SELECT
        sp.specialty_name,
        count(*) FILTER (WHERE i.discharge_disposition <> 'transferred') AS denom_primary,
        count(rm.encounter_id) FILTER (WHERE i.discharge_disposition <> 'transferred') AS readmits_primary,
        count(*) AS denom_sensitivity,
        count(rm.encounter_id) AS readmits_sensitivity
    FROM index_stays AS i
    JOIN clinical.specialties AS sp
        ON sp.specialty_id = i.specialty_id
    LEFT JOIN readmitted AS rm
        ON rm.encounter_id = i.encounter_id
    GROUP BY sp.specialty_name
)
SELECT
    specialty_name,
    denom_primary,
    readmits_primary,
    round(100.0 * readmits_primary / nullif(denom_primary, 0), 2) AS rate_primary_pct,
    denom_sensitivity,
    readmits_sensitivity,
    round(100.0 * readmits_sensitivity / nullif(denom_sensitivity, 0), 2) AS rate_sensitivity_pct,
    round(100.0 * readmits_primary / nullif(denom_primary, 0)
          - 100.0 * readmits_sensitivity / nullif(denom_sensitivity, 0), 2) AS delta_pp
FROM per_specialty
ORDER BY delta_pp, specialty_name;
