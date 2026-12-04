-- The join fans out to one row per diagnosis row x procedure row on an encounter;
-- count(DISTINCT d.encounter_id) collapses that fan-out, one encounter per code pair.
SELECT
    d.icd10_code,
    d.icd10_description,
    p.cpt_code,
    p.cpt_description,
    count(DISTINCT d.encounter_id) AS encounters
FROM clinical.diagnoses AS d
JOIN clinical.procedures AS p
    ON p.encounter_id = d.encounter_id
WHERE d.is_primary
GROUP BY d.icd10_code, d.icd10_description, p.cpt_code, p.cpt_description
ORDER BY encounters DESC, d.icd10_code, p.cpt_code
LIMIT 50;
