-- Money recorded on negative-charge rows, which have no positive partner row.
SELECT
    count(*) AS rows,
    round(sum(charge_amount), 2) AS charged,
    round(sum(paid_amount), 2) AS paid
FROM clinical.billing
WHERE charge_amount < 0;

-- Distinct keys behind the orphan counts.
SELECT
    (SELECT count(DISTINCT encounter_id)
     FROM clinical.billing AS b
     WHERE NOT EXISTS (SELECT 1 FROM clinical.encounters AS e WHERE e.encounter_id = b.encounter_id)) AS orphan_billing_encounters,
    (SELECT count(DISTINCT patient_id)
     FROM clinical.encounters AS e
     WHERE NOT EXISTS (SELECT 1 FROM clinical.patients AS p WHERE p.patient_id = e.patient_id)) AS unknown_patients,
    (SELECT count(DISTINCT provider_id)
     FROM clinical.encounters AS e
     WHERE NOT EXISTS (SELECT 1 FROM clinical.providers AS p WHERE p.provider_id = e.provider_id)) AS unknown_providers;

-- What the exact duplicate encounters carry with them.
WITH exact_duplicates AS (
    SELECT
        patient_id, provider_id, department_id, visit_type, admission_date,
        discharge_date, admission_source, discharge_disposition, specialty_id
    FROM clinical.encounters
    GROUP BY
        patient_id, provider_id, department_id, visit_type, admission_date,
        discharge_date, admission_source, discharge_disposition, specialty_id
    HAVING count(*) > 1
),
duplicate_encounters AS (
    SELECT e.encounter_id
    FROM clinical.encounters AS e
    JOIN exact_duplicates AS d
        ON d.patient_id = e.patient_id
       AND d.visit_type = e.visit_type
       AND d.admission_date = e.admission_date
       AND d.specialty_id = e.specialty_id
       AND d.discharge_date IS NOT DISTINCT FROM e.discharge_date
       AND d.department_id IS NOT DISTINCT FROM e.department_id
)
SELECT
    count(*) AS encounters_in_duplicate_groups,
    (SELECT count(*) FROM clinical.diagnoses AS dg JOIN duplicate_encounters AS de ON de.encounter_id = dg.encounter_id) AS diagnosis_rows,
    (SELECT count(*) FROM clinical.procedures AS pr JOIN duplicate_encounters AS de ON de.encounter_id = pr.encounter_id) AS procedure_rows,
    (SELECT round(sum(b.charge_amount), 2) FROM clinical.billing AS b JOIN duplicate_encounters AS de ON de.encounter_id = b.encounter_id) AS charged
FROM duplicate_encounters;

-- Question 2 as written: the same condition split across spellings.
SELECT icd10_code, count(*) AS primary_diagnoses
FROM clinical.diagnoses
WHERE is_primary
GROUP BY icd10_code
ORDER BY primary_diagnoses DESC
LIMIT 10;

-- Question 2 after removing the dots: the same condition counted once.
SELECT
    replace(upper(icd10_code), '.', '') AS bare_code,
    count(*) AS primary_diagnoses,
    count(DISTINCT icd10_code) AS spellings
FROM clinical.diagnoses
WHERE is_primary
GROUP BY replace(upper(icd10_code), '.', '')
ORDER BY primary_diagnoses DESC
LIMIT 10;

-- How much of question 2 sits on a split code.
SELECT
    count(*) AS primary_diagnoses,
    count(*) FILTER (WHERE split) AS on_a_split_code,
    round(100.0 * count(*) FILTER (WHERE split) / count(*), 1) AS on_a_split_code_pct
FROM (
    SELECT
        d.diagnosis_id,
        count(DISTINCT d2.icd10_code) OVER (PARTITION BY replace(upper(d.icd10_code), '.', '')) > 1 AS split
    FROM clinical.diagnoses AS d
    JOIN clinical.diagnoses AS d2
        ON replace(upper(d2.icd10_code), '.', '') = replace(upper(d.icd10_code), '.', '')
    WHERE d.is_primary
) AS marked;
