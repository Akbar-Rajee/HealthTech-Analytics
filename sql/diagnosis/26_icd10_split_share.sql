-- How much of question 2 sits on a condition recorded under two spellings.
WITH spellings AS (
    SELECT
        replace(upper(icd10_code), '.', '') AS bare_code,
        count(DISTINCT icd10_code) AS spellings
    FROM clinical.diagnoses
    GROUP BY replace(upper(icd10_code), '.', '')
)
SELECT
    count(*) AS primary_diagnoses,
    count(*) FILTER (WHERE s.spellings > 1) AS on_a_split_code,
    round(100.0 * count(*) FILTER (WHERE s.spellings > 1) / count(*), 1) AS on_a_split_code_pct
FROM clinical.diagnoses AS d
JOIN spellings AS s
    ON s.bare_code = replace(upper(d.icd10_code), '.', '')
WHERE d.is_primary;
