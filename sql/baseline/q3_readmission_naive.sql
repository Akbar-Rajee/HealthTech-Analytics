-- measure-timeout: 120
-- measure-warm: 1
-- The readmission question spelled the obvious way: for each index discharge,
-- ask whether any later inpatient encounter exists. Kept as evidence of what
-- the clinical schema costs; q3_readmission_set_based.sql answers the same
-- definition in a form the planner can hash.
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
attributed AS (
    SELECT
        i.specialty_id,
        EXISTS (
            SELECT 1
            FROM clinical.encounters AS r
            WHERE r.patient_id = i.patient_id
              AND r.visit_type = 'inpatient'
              AND r.encounter_id <> i.encounter_id
              AND r.admission_date > i.discharge_date
              AND r.admission_date <= i.discharge_date + 30
        ) AS readmitted
    FROM index_discharges AS i
)
SELECT
    sp.specialty_name,
    count(*) AS index_discharges,
    count(*) FILTER (WHERE a.readmitted) AS readmissions,
    round(100.0 * count(*) FILTER (WHERE a.readmitted) / count(*), 2) AS readmission_rate_pct
FROM attributed AS a
JOIN clinical.specialties AS sp
    ON sp.specialty_id = a.specialty_id
GROUP BY sp.specialty_name
ORDER BY readmission_rate_pct DESC;
