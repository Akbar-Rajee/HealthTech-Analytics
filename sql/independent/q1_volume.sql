-- Independent answer for q1: the same question recomputed from the clinical
-- tables. The only rule carried over is the documented exclusion of exact
-- duplicate encounters (lowest id kept), which the clinical extract needs to
-- answer the question consistently with the published facts.
-- Reads clinical.* only, so it does not depend on the layer's facts or marts.

WITH ranked AS (
    SELECT
        encounter_id,
        patient_id,
        specialty_id,
        visit_type,
        admission_date,
        row_number() OVER (
            PARTITION BY patient_id, provider_id, department_id, visit_type,
                         admission_date, discharge_date, admission_source,
                         discharge_disposition, specialty_id
            ORDER BY encounter_id
        ) AS rn
    FROM clinical.encounters
)
SELECT
    COALESCE(sp.specialty_name, 'Unknown') AS specialty_name,
    date_trunc('month', e.admission_date)::date AS month,
    e.visit_type,
    count(*) AS encounters,
    count(DISTINCT e.patient_id) AS patients
FROM ranked AS e
JOIN clinical.specialties AS sp ON sp.specialty_id = e.specialty_id
WHERE e.rn = 1
GROUP BY 1, 2, 3
ORDER BY 1, 2, 3;
