-- Build every table in the target schema from the clinical extract.
-- build_reporting.sh passes :build_schema. Duplicates leave the facts for the
-- quarantine tables, ICD-10 codes are normalised, and provider versions are
-- carried forward when a previous build is published (ADR-003, ADR-004).

INSERT INTO :"build_schema".dim_date (date_key, year, month, day, day_of_week, is_weekend)
SELECT
    day::date,
    EXTRACT(year FROM day)::smallint,
    EXTRACT(month FROM day)::smallint,
    EXTRACT(day FROM day)::smallint,
    EXTRACT(isodow FROM day)::smallint,
    EXTRACT(isodow FROM day) IN (6, 7)
FROM generate_series(
    (SELECT min(admission_date) FROM clinical.encounters),
    (SELECT max(admission_date) FROM clinical.encounters),
    interval '1 day'
) AS day;

INSERT INTO :"build_schema".dim_specialty (specialty_id, specialty_name)
SELECT specialty_id, COALESCE(specialty_name, 'Unknown') FROM clinical.specialties;

INSERT INTO :"build_schema".dim_department (department_id, department_name, hospital_id, hospital_name)
SELECT department_id, COALESCE(department_name, 'Unknown'), hospital_id, hospital_name
FROM clinical.departments;

-- 1 and 2 are left as unknown rather than guessed: the extract does not say
-- which is female and which is male (finding 13).
INSERT INTO :"build_schema".dim_patient (
    patient_id, sex_as_recorded, sex, date_of_birth, birth_anomaly, city, region, registered_at
)
SELECT
    patient_id,
    sex,
    CASE
        WHEN lower(btrim(sex)) IN ('f', 'female') THEN 'female'
        WHEN lower(btrim(sex)) IN ('m', 'male') THEN 'male'
        ELSE 'unknown'
    END,
    date_of_birth,
    CASE
        WHEN date_of_birth > CURRENT_DATE THEN 'future'
        WHEN date_of_birth < DATE '1900-01-01' THEN 'pre_1900'
        WHEN date_of_birth > registered_at THEN 'registered_before_birth'
    END,
    city,
    region,
    registered_at
FROM clinical.patients;

INSERT INTO :"build_schema".dim_condition (condition_key, icd10_description, raw_spellings)
SELECT
    replace(upper(icd10_code), '.', ''),
    min(icd10_description),
    count(DISTINCT icd10_code)
FROM clinical.diagnoses
GROUP BY replace(upper(icd10_code), '.', '');

INSERT INTO :"build_schema".dim_procedure (cpt_code, cpt_description)
SELECT cpt_code, min(cpt_description)
FROM clinical.procedures
GROUP BY cpt_code;

SET myapp.build_schema = :'build_schema';

DO $$
DECLARE
    target    text := current_setting('myapp.build_schema');
    first_day date;
BEGIN
    SELECT min(admission_date) INTO first_day FROM clinical.encounters;

    IF to_regclass('reporting.dim_provider_history') IS NULL THEN
        EXECUTE format(
            'INSERT INTO %I.dim_provider_history
                 (provider_id, department_id, specialty_id, valid_from, valid_to, is_current, confidence)
             SELECT provider_id, department_id, specialty_id, $1, NULL, true, ''reconstructed''
             FROM clinical.providers',
            target) USING first_day;
    ELSE
        EXECUTE format(
            'INSERT INTO %I.dim_provider_history
                 (provider_key, provider_id, department_id, specialty_id,
                  valid_from, valid_to, is_current, confidence, loaded_at)
             SELECT provider_key, provider_id, department_id, specialty_id,
                    valid_from, valid_to, is_current, confidence, loaded_at
             FROM reporting.dim_provider_history',
            target);
        EXECUTE format(
            'SELECT setval(pg_get_serial_sequence(%L, %L),
                           COALESCE((SELECT max(provider_key) FROM %I.dim_provider_history), 0) + 1,
                           false)',
            target || '.dim_provider_history', 'provider_key', target);
        EXECUTE format(
            'UPDATE %I.dim_provider_history AS h
             SET valid_to = CURRENT_DATE - 1, is_current = false
             FROM clinical.providers AS p
             WHERE h.provider_id = p.provider_id
               AND h.is_current
               AND (h.department_id IS DISTINCT FROM p.department_id
                    OR h.specialty_id IS DISTINCT FROM p.specialty_id)',
            target);
        EXECUTE format(
            'INSERT INTO %I.dim_provider_history
                 (provider_id, department_id, specialty_id, valid_from, valid_to, is_current, confidence)
             SELECT p.provider_id, p.department_id, p.specialty_id, CURRENT_DATE, NULL, true, ''observed''
             FROM clinical.providers AS p
             WHERE NOT EXISTS (
                 SELECT 1 FROM %I.dim_provider_history AS h
                 WHERE h.provider_id = p.provider_id AND h.is_current
             )',
            target, target);
    END IF;
END $$;

-- Exact duplicate encounters keep the lowest id; the rest are quarantined
-- (owner decision at the Phase 2 checkpoint).
INSERT INTO :"build_schema".quarantine_encounter (encounter_id, reason)
SELECT encounter_id, 'exact_duplicate'
FROM (
    SELECT
        encounter_id,
        row_number() OVER (
            PARTITION BY patient_id, provider_id, department_id, visit_type,
                         admission_date, discharge_date, admission_source,
                         discharge_disposition, specialty_id
            ORDER BY encounter_id
        ) AS rn
    FROM clinical.encounters
) AS ranked
WHERE rn > 1;

INSERT INTO :"build_schema".fact_encounter (
    encounter_id, patient_id, provider_key, specialty_id, department_id,
    admission_date, discharge_date, visit_type, admission_source,
    discharge_disposition, length_of_stay_days
)
SELECT
    e.encounter_id,
    e.patient_id,
    ph.provider_key,
    e.specialty_id,
    e.department_id,
    e.admission_date,
    e.discharge_date,
    e.visit_type,
    e.admission_source,
    e.discharge_disposition,
    e.discharge_date - e.admission_date
FROM clinical.encounters AS e
LEFT JOIN LATERAL (
    SELECT h.provider_key
    FROM :"build_schema".dim_provider_history AS h
    WHERE h.provider_id = e.provider_id
      AND e.admission_date >= h.valid_from
      AND (h.valid_to IS NULL OR e.admission_date <= h.valid_to)
    ORDER BY h.valid_from DESC
    LIMIT 1
) AS ph ON true
WHERE NOT EXISTS (
    SELECT 1 FROM :"build_schema".quarantine_encounter AS q
    WHERE q.encounter_id = e.encounter_id
);

-- Diagnosis-level quarantine, mutually exclusive with the encounter-level one:
-- a diagnosis on a quarantined encounter is accounted for by
-- diagnoses_on_quarantined in the audit, not here. orphan_encounter covers a
-- diagnosis whose encounter does not exist at all; duplicate_diagnosis_row
-- covers a repeated (encounter, code, primary) among retained encounters.
INSERT INTO :"build_schema".quarantine_diagnosis (diagnosis_id, reason)
SELECT diagnosis_id, reason
FROM (
    SELECT
        d.diagnosis_id,
        CASE
            WHEN NOT EXISTS (
                SELECT 1 FROM clinical.encounters AS e
                WHERE e.encounter_id = d.encounter_id
            ) THEN 'orphan_encounter'
            WHEN row_number() OVER (
                PARTITION BY d.encounter_id, d.icd10_code, d.is_primary
                ORDER BY d.diagnosis_id
            ) > 1 THEN 'duplicate_diagnosis_row'
        END AS reason
    FROM clinical.diagnoses AS d
    WHERE NOT EXISTS (
        SELECT 1 FROM :"build_schema".quarantine_encounter AS q
        WHERE q.encounter_id = d.encounter_id
    )
) AS ranked
WHERE reason IS NOT NULL;

INSERT INTO :"build_schema".fact_diagnosis (
    diagnosis_id, encounter_id, condition_key, icd10_code_raw,
    is_primary, is_designated_primary
)
SELECT
    d.diagnosis_id,
    d.encounter_id,
    replace(upper(d.icd10_code), '.', ''),
    d.icd10_code,
    d.is_primary,
    d.is_primary AND row_number() OVER (
        PARTITION BY d.encounter_id, d.is_primary
        ORDER BY d.diagnosed_at NULLS LAST,
                 replace(upper(d.icd10_code), '.', ''),
                 d.diagnosis_id
    ) = 1
FROM clinical.diagnoses AS d
JOIN :"build_schema".fact_encounter AS e ON e.encounter_id = d.encounter_id
WHERE NOT EXISTS (
    SELECT 1 FROM :"build_schema".quarantine_diagnosis AS q
    WHERE q.diagnosis_id = d.diagnosis_id
);

INSERT INTO :"build_schema".fact_procedure (procedure_id, encounter_id, cpt_code)
SELECT p.procedure_id, p.encounter_id, p.cpt_code
FROM clinical.procedures AS p
JOIN :"build_schema".fact_encounter AS e ON e.encounter_id = p.encounter_id;

INSERT INTO :"build_schema".quarantine_billing (billing_id, reason)
SELECT
    b.billing_id,
    CASE
        WHEN NOT EXISTS (
            SELECT 1 FROM clinical.encounters AS e WHERE e.encounter_id = b.encounter_id
        ) THEN 'orphan_encounter'
        ELSE 'duplicate_encounter'
    END
FROM clinical.billing AS b
WHERE NOT EXISTS (
    SELECT 1 FROM :"build_schema".fact_encounter AS e
    WHERE e.encounter_id = b.encounter_id
);

INSERT INTO :"build_schema".fact_billing (
    billing_id, encounter_id, charge_amount, paid_amount,
    payer_type, payment_status, billed_at, payment_state
)
SELECT
    b.billing_id,
    b.encounter_id,
    b.charge_amount,
    b.paid_amount,
    b.payer_type,
    b.payment_status,
    b.billed_at,
    CASE
        WHEN b.charge_amount IS NULL OR b.paid_amount IS NULL THEN 'missing_amount'
        WHEN b.charge_amount < 0 THEN 'negative_charge'
        WHEN b.paid_amount <= 0 THEN 'unpaid'
        WHEN b.paid_amount >= b.charge_amount THEN 'paid'
        ELSE 'part_paid'
    END
FROM clinical.billing AS b
JOIN :"build_schema".fact_encounter AS e ON e.encounter_id = b.encounter_id;

-- One row per designated primary condition and procedure; see ADR-002.
INSERT INTO :"build_schema".bridge_diagnosis_procedure (encounter_id, diagnosis_id, procedure_id)
SELECT d.encounter_id, d.diagnosis_id, p.procedure_id
FROM :"build_schema".fact_diagnosis AS d
JOIN :"build_schema".fact_procedure AS p ON p.encounter_id = d.encounter_id
WHERE d.is_designated_primary;

INSERT INTO :"build_schema".mart_volume_monthly (month, specialty_id, visit_type, encounters, patients)
SELECT
    date_trunc('month', admission_date)::date,
    specialty_id,
    visit_type,
    count(*),
    count(DISTINCT patient_id)
FROM :"build_schema".fact_encounter
GROUP BY 1, 2, 3;

INSERT INTO :"build_schema".mart_condition_procedure (
    month, specialty_id, condition_key, cpt_code, encounters
)
SELECT
    date_trunc('month', e.admission_date)::date,
    e.specialty_id,
    d.condition_key,
    p.cpt_code,
    count(DISTINCT e.encounter_id)
FROM :"build_schema".bridge_diagnosis_procedure AS b
JOIN :"build_schema".fact_encounter AS e ON e.encounter_id = b.encounter_id
JOIN :"build_schema".fact_diagnosis AS d ON d.diagnosis_id = b.diagnosis_id
JOIN :"build_schema".fact_procedure AS p ON p.procedure_id = b.procedure_id
GROUP BY 1, 2, 3, 4;

-- Transfers are out of the primary index and carried in the sensitivity
-- columns (Phase 2 decision; ADR-002 context).
INSERT INTO :"build_schema".mart_readmission (
    month, specialty_id, index_stays, readmissions, rate_pct,
    index_stays_sensitivity, readmissions_sensitivity, rate_sensitivity_pct
)
WITH index_stays AS (
    SELECT
        encounter_id, patient_id, specialty_id, discharge_date,
        discharge_disposition,
        date_trunc('month', discharge_date)::date AS month
    FROM :"build_schema".fact_encounter
    WHERE visit_type = 'inpatient'
      AND discharge_date IS NOT NULL
      AND discharge_date >= admission_date
      AND discharge_disposition IS NOT NULL
      AND discharge_disposition NOT IN ('expired', 'planned_readmission')
),
readmitted AS (
    SELECT i.encounter_id
    FROM index_stays AS i
    JOIN :"build_schema".fact_encounter AS r
        ON r.patient_id = i.patient_id
       AND r.visit_type = 'inpatient'
       AND r.encounter_id <> i.encounter_id
       AND r.admission_date > i.discharge_date
       AND r.admission_date <= i.discharge_date + 30
    GROUP BY i.encounter_id
)
SELECT
    i.month,
    i.specialty_id,
    count(*) FILTER (WHERE i.discharge_disposition <> 'transferred'),
    count(rm.encounter_id) FILTER (WHERE i.discharge_disposition <> 'transferred'),
    round(
        100.0 * count(rm.encounter_id) FILTER (WHERE i.discharge_disposition <> 'transferred')
        / nullif(count(*) FILTER (WHERE i.discharge_disposition <> 'transferred'), 0),
        2
    ),
    count(*),
    count(rm.encounter_id),
    round(100.0 * count(rm.encounter_id) / nullif(count(*), 0), 2)
FROM index_stays AS i
LEFT JOIN readmitted AS rm ON rm.encounter_id = i.encounter_id
GROUP BY i.month, i.specialty_id;

-- Revenue is grouped by admission month because billed_at is the admission date
-- (finding 2). Outstanding is floored at zero per row (finding 7); negative
-- charges and overpayments are shown separately (finding 6).
INSERT INTO :"build_schema".mart_revenue_monthly (
    month, specialty_id, charged_total, paid_total, outstanding,
    negative_charge_paid, overpayment_excess, net
)
SELECT
    date_trunc('month', e.admission_date)::date,
    e.specialty_id,
    sum(b.charge_amount),
    sum(b.paid_amount),
    sum(GREATEST(b.charge_amount - b.paid_amount, 0)),
    sum(b.paid_amount) FILTER (WHERE b.charge_amount < 0),
    sum(GREATEST(b.paid_amount - b.charge_amount, 0)),
    sum(b.paid_amount)
FROM :"build_schema".fact_billing AS b
JOIN :"build_schema".fact_encounter AS e ON e.encounter_id = b.encounter_id
GROUP BY 1, 2;

ANALYZE :"build_schema".dim_patient;
ANALYZE :"build_schema".dim_provider_history;
ANALYZE :"build_schema".fact_encounter;
ANALYZE :"build_schema".fact_diagnosis;
ANALYZE :"build_schema".fact_procedure;
ANALYZE :"build_schema".fact_billing;
ANALYZE :"build_schema".bridge_diagnosis_procedure;
ANALYZE :"build_schema".mart_volume_monthly;
ANALYZE :"build_schema".mart_condition_procedure;
ANALYZE :"build_schema".mart_readmission;
ANALYZE :"build_schema".mart_revenue_monthly;
