-- The last column subtracts encounters that have any diagnosis row from all
-- encounters, so it assumes every diagnosis encounter_id resolves. An orphan
-- diagnosis row would be counted here as an encounter with no diagnosis.
WITH per_encounter AS (
    SELECT
        encounter_id,
        count(*) FILTER (WHERE is_primary) AS primaries
    FROM clinical.diagnoses
    GROUP BY encounter_id
)
SELECT
    count(*) FILTER (WHERE primaries = 1) AS exactly_one_primary,
    count(*) FILTER (WHERE primaries > 1) AS more_than_one_primary,
    sum(GREATEST(primaries - 1, 0)) AS extra_primary_rows,
    (SELECT count(*) FROM clinical.encounters) - count(*) AS encounters_with_no_diagnosis_row
FROM per_encounter;
