WITH duplicate_keys AS (
    SELECT
        patient_id,
        provider_id,
        department_id,
        visit_type,
        admission_date,
        discharge_date,
        admission_source,
        discharge_disposition,
        specialty_id
    FROM clinical.encounters
    GROUP BY
        patient_id, provider_id, department_id, visit_type, admission_date,
        discharge_date, admission_source, discharge_disposition, specialty_id
    HAVING count(*) > 1
),
duplicate_encounters AS (
    SELECT e.encounter_id
    FROM clinical.encounters AS e
    JOIN duplicate_keys AS d
        ON d.patient_id = e.patient_id
       AND d.provider_id IS NOT DISTINCT FROM e.provider_id
       AND d.department_id IS NOT DISTINCT FROM e.department_id
       AND d.visit_type = e.visit_type
       AND d.admission_date = e.admission_date
       AND d.discharge_date IS NOT DISTINCT FROM e.discharge_date
       AND d.admission_source = e.admission_source
       AND d.discharge_disposition = e.discharge_disposition
       AND d.specialty_id = e.specialty_id
)
SELECT
    count(*) AS encounters_in_duplicate_groups,
    (SELECT count(*) FROM clinical.diagnoses AS dg
     JOIN duplicate_encounters AS de ON de.encounter_id = dg.encounter_id) AS diagnosis_rows,
    (SELECT count(*) FROM clinical.procedures AS pr
     JOIN duplicate_encounters AS de ON de.encounter_id = pr.encounter_id) AS procedure_rows,
    (SELECT round(sum(b.charge_amount), 2) FROM clinical.billing AS b
     JOIN duplicate_encounters AS de ON de.encounter_id = b.encounter_id) AS charged
FROM duplicate_encounters;
