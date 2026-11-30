-- 1. Are the extra orphans explained by null keys?
SELECT
    count(*) FILTER (WHERE encounter_id IS NULL) AS billing_null_encounter,
    count(*) FILTER (WHERE patient_id IS NULL) AS encounter_null_patient,
    count(*) FILTER (WHERE provider_id IS NULL) AS encounter_null_provider
FROM clinical.billing AS b
CROSS JOIN LATERAL (SELECT NULL::integer AS patient_id, NULL::integer AS provider_id) AS dummy
WHERE false;

SELECT count(*) AS billing_null_encounter FROM clinical.billing WHERE encounter_id IS NULL;
SELECT count(*) AS encounters_null_patient FROM clinical.encounters WHERE patient_id IS NULL;
SELECT count(*) AS encounters_null_provider FROM clinical.encounters WHERE provider_id IS NULL;

-- 2. Orphan encounter ids: do they look like real ids?
SELECT b.encounter_id, count(*) AS rows
FROM clinical.billing AS b
WHERE NOT EXISTS (SELECT 1 FROM clinical.encounters AS e WHERE e.encounter_id = b.encounter_id)
GROUP BY b.encounter_id
ORDER BY b.encounter_id
LIMIT 5;

-- 3. Unknown patient and provider ids in encounters.
SELECT e.patient_id, count(*) AS rows
FROM clinical.encounters AS e
WHERE NOT EXISTS (SELECT 1 FROM clinical.patients AS p WHERE p.patient_id = e.patient_id)
GROUP BY e.patient_id
ORDER BY e.patient_id
LIMIT 5;

SELECT e.provider_id, count(*) AS rows
FROM clinical.encounters AS e
WHERE NOT EXISTS (SELECT 1 FROM clinical.providers AS p WHERE p.provider_id = e.provider_id)
GROUP BY e.provider_id
ORDER BY e.provider_id
LIMIT 5;

-- 4. Billing date spread, recomputed explicitly.
SELECT
    min(b.billed_at - e.admission_date) AS min_days,
    max(b.billed_at - e.admission_date) AS max_days,
    count(*) FILTER (WHERE b.billed_at > e.admission_date) AS billed_after_admission,
    count(*) FILTER (WHERE b.billed_at > e.discharge_date) AS billed_after_discharge_null_unsafe
FROM clinical.billing AS b
JOIN clinical.encounters AS e ON e.encounter_id = b.encounter_id;

-- 5. Do department names line up with specialty names?
SELECT
    (SELECT count(*) FROM clinical.departments) AS departments,
    (SELECT count(*) FROM clinical.specialties) AS specialties,
    (SELECT count(*)
     FROM clinical.departments AS d
     JOIN clinical.specialties AS s ON s.specialty_name = d.department_name) AS matching_names;

-- 6. Encounter department vs encounter specialty through names.
SELECT
    count(*) AS with_department,
    count(*) FILTER (WHERE d.department_name <> s.specialty_name) AS department_name_differs
FROM clinical.encounters AS e
JOIN clinical.departments AS d ON d.department_id = e.department_id
JOIN clinical.specialties AS s ON s.specialty_id = e.specialty_id;

-- 7. Are diagnosis duplicates identical in every column except the id?
SELECT
    count(*) AS duplicate_groups,
    count(*) FILTER (WHERE distinct_dates > 1) AS groups_with_different_dates
FROM (
    SELECT
        encounter_id,
        icd10_code,
        is_primary,
        count(*) AS rows_in_group,
        count(DISTINCT diagnosed_at) AS distinct_dates
    FROM clinical.diagnoses
    GROUP BY encounter_id, icd10_code, is_primary
    HAVING count(*) > 1
) AS duplicates;

-- 8. When are the open inpatient stays?
SELECT
    date_trunc('month', admission_date)::date AS month,
    count(*) AS open_stays
FROM clinical.encounters
WHERE visit_type = 'inpatient' AND discharge_date IS NULL
GROUP BY date_trunc('month', admission_date)::date
ORDER BY month;

-- 9. What are the encounters with neither diagnosis nor billing?
SELECT
    visit_type,
    count(*) AS encounters
FROM clinical.encounters AS e
WHERE NOT EXISTS (SELECT 1 FROM clinical.diagnoses AS d WHERE d.encounter_id = e.encounter_id)
GROUP BY visit_type
ORDER BY visit_type;

-- 10. Do negative charges come with a positive row on the same encounter?
SELECT
    count(*) AS negative_charge_rows,
    count(*) FILTER (WHERE has_positive) AS encounter_also_has_positive_charge,
    count(DISTINCT encounter_id) AS encounters_touched
FROM (
    SELECT
        b.encounter_id,
        EXISTS (
            SELECT 1 FROM clinical.billing AS other
            WHERE other.encounter_id = b.encounter_id
              AND other.billing_id <> b.billing_id
              AND other.charge_amount > 0
        ) AS has_positive
    FROM clinical.billing AS b
    WHERE b.charge_amount < 0
) AS negatives;

-- 11. How big are the overpayments?
SELECT
    count(*) AS rows,
    round(min(paid_amount - charge_amount), 2) AS smallest,
    round(percentile_cont(0.5) WITHIN GROUP (ORDER BY paid_amount - charge_amount), 2) AS median,
    round(max(paid_amount - charge_amount), 2) AS largest
FROM clinical.billing
WHERE paid_amount > charge_amount;
