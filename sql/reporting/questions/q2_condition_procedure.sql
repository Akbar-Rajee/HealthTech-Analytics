SELECT
    c.condition_key AS icd10_code,
    c.icd10_description,
    p.cpt_code,
    p.cpt_description,
    sum(m.encounters) AS encounters
FROM reporting.mart_condition_procedure AS m
JOIN reporting.dim_condition AS c ON c.condition_key = m.condition_key
JOIN reporting.dim_procedure AS p ON p.cpt_code = m.cpt_code
GROUP BY c.condition_key, c.icd10_description, p.cpt_code, p.cpt_description
ORDER BY encounters DESC, icd10_code, cpt_code
LIMIT 50;
