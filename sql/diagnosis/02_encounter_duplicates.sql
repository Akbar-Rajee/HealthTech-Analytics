-- Same patient, same day, same visit type: two rows that could be one visit.
SELECT
    count(*) AS duplicate_groups,
    sum(rows_in_group) AS rows_in_groups
FROM (
    SELECT
        patient_id,
        admission_date,
        visit_type,
        count(*) AS rows_in_group
    FROM clinical.encounters
    GROUP BY patient_id, admission_date, visit_type
    HAVING count(*) > 1
) AS duplicates;

-- The stricter version: every descriptive column identical.
SELECT
    count(*) AS exact_duplicate_groups,
    sum(rows_in_group) AS rows_in_groups
FROM (
    SELECT
        patient_id,
        provider_id,
        department_id,
        visit_type,
        admission_date,
        discharge_date,
        admission_source,
        discharge_disposition,
        specialty_id,
        count(*) AS rows_in_group
    FROM clinical.encounters
    GROUP BY
        patient_id, provider_id, department_id, visit_type, admission_date,
        discharge_date, admission_source, discharge_disposition, specialty_id
    HAVING count(*) > 1
) AS duplicates;
