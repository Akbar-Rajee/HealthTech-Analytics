SELECT
    count(*) AS duplicate_groups,
    coalesce(sum(rows_in_group), 0) AS rows_in_groups
FROM (
    SELECT
        encounter_id,
        cpt_code,
        performed_at,
        count(*) AS rows_in_group
    FROM clinical.procedures
    GROUP BY encounter_id, cpt_code, performed_at
    HAVING count(*) > 1
) AS duplicates;
