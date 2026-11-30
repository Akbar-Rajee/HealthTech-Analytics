-- Does the same condition appear under several spellings?
WITH per_bare_code AS (
    SELECT
        replace(upper(icd10_code), '.', '') AS bare_code,
        count(DISTINCT icd10_code) AS spellings,
        string_agg(DISTINCT icd10_code, ', ' ORDER BY icd10_code) AS examples
    FROM clinical.diagnoses
    GROUP BY replace(upper(icd10_code), '.', '')
)
SELECT
    sum(spellings) AS distinct_codes_as_written,
    count(*) AS distinct_codes_without_dots,
    count(*) FILTER (WHERE spellings > 1) AS codes_with_more_than_one_spelling
FROM per_bare_code;

SELECT
    replace(upper(icd10_code), '.', '') AS bare_code,
    count(DISTINCT icd10_code) AS spellings,
    string_agg(DISTINCT icd10_code, ', ' ORDER BY icd10_code) AS examples
FROM clinical.diagnoses
GROUP BY replace(upper(icd10_code), '.', '')
HAVING count(DISTINCT icd10_code) > 1
ORDER BY spellings DESC, bare_code;
