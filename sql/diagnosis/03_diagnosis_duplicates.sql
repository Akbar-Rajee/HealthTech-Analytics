SELECT
    count(*) AS duplicate_groups,
    sum(rows_in_group) AS rows_in_groups
FROM (
    SELECT
        encounter_id,
        icd10_code,
        is_primary,
        count(*) AS rows_in_group
    FROM clinical.diagnoses
    GROUP BY encounter_id, icd10_code, is_primary
    HAVING count(*) > 1
) AS duplicates;
