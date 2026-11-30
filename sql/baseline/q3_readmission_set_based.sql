-- Same definition as q3_readmission_naive.sql: an index discharge is an
-- inpatient stay that ended alive and was not planned, and a readmission is any
-- later inpatient admission within 30 days, day 30 included. This form joins
-- all candidate returns once and deduplicates per index encounter, which is what
-- lets the planner hash on patient_id instead of rescanning encounters per row.
WITH index_discharges AS (
    SELECT
        e.encounter_id,
        e.patient_id,
        e.specialty_id,
        e.discharge_date
    FROM clinical.encounters AS e
    WHERE e.visit_type = 'inpatient'
      AND e.discharge_date IS NOT NULL
      AND e.discharge_disposition NOT IN ('expired', 'planned_readmission')
),
readmitted AS (
    SELECT i.encounter_id
    FROM index_discharges AS i
    JOIN clinical.encounters AS r
        ON r.patient_id = i.patient_id
       AND r.visit_type = 'inpatient'
       AND r.encounter_id <> i.encounter_id
       AND r.admission_date > i.discharge_date
       AND r.admission_date <= i.discharge_date + 30
    GROUP BY i.encounter_id
)
SELECT
    sp.specialty_name,
    count(*) AS index_discharges,
    count(rm.encounter_id) AS readmissions,
    round(100.0 * count(rm.encounter_id) / count(*), 2) AS readmission_rate_pct
FROM index_discharges AS i
JOIN clinical.specialties AS sp
    ON sp.specialty_id = i.specialty_id
LEFT JOIN readmitted AS rm
    ON rm.encounter_id = i.encounter_id
GROUP BY sp.specialty_name
ORDER BY readmission_rate_pct DESC;
