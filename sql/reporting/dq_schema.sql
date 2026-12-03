-- Data-quality scorecard. One row per finding in docs/findings.md, measured on
-- the clinical extract itself, plus the history of every build's measurement.
-- scripts/scorecard.sh runs the comparison; dq_scorecard.sql writes the history
-- row. See ADR-005 and docs/improvement-beyond-the-brief.md.

CREATE SCHEMA IF NOT EXISTS reporting;

-- Scale labels the gate accepts. A scale enters this table once, deliberately,
-- through scripts/scorecard.sh --register-scale; a missing or misspelled --label
-- has no row here and never reaches a measurement. An unregistered label has no
-- baseline, so every check would read 'new' and the build would publish without
-- a comparison (ADR-005).
CREATE TABLE IF NOT EXISTS reporting.dq_scale (
    scale_label   text PRIMARY KEY,
    registered_at timestamptz NOT NULL DEFAULT now(),
    note          text
);

-- Size the label was loaded with, recorded by scripts/load_clinical.sh after a
-- successful load. NULL means no extract has been recorded for the scale, and
-- the gate refuses to measure one. ALTER rather than a column in the CREATE so
-- an existing gate picks it up on the next run.
ALTER TABLE reporting.dq_scale
    ADD COLUMN IF NOT EXISTS expected_encounters bigint;
ALTER TABLE reporting.dq_scale
    ADD COLUMN IF NOT EXISTS recorded_at timestamptz;
ALTER TABLE reporting.dq_scale
    ADD COLUMN IF NOT EXISTS extract_hash text;

INSERT INTO reporting.dq_scale (scale_label, note)
VALUES
    ('given', 'extract as provided'),
    ('x3.6', 'default growth factor, about 500,000 encounters'),
    ('x10.8', 'three times the default factor, about 1.5 million encounters')
ON CONFLICT (scale_label) DO NOTHING;

-- Tolerance is the percentage change in the rate per 1,000 exposed rows, so a
-- larger extract does not trip the gate on volume alone. Tight bands sit on the
-- checks where a move changes a published number or a definition (billing date,
-- ICD-10 spellings, readmission denominator). Wide bands sit on small integer
-- counts, where one extra row is already a visible percentage change.
CREATE OR REPLACE VIEW reporting.dq_check AS
WITH
    duplicate_encounters AS (
        SELECT COALESCE(sum(rows_in_group - 1), 0) AS extra_rows
        FROM (
            SELECT count(*) AS rows_in_group
            FROM clinical.encounters
            GROUP BY patient_id, provider_id, department_id, visit_type,
                     admission_date, discharge_date, admission_source,
                     discharge_disposition, specialty_id
            HAVING count(*) > 1
        ) AS groups
    ),
    duplicate_diagnoses AS (
        SELECT COALESCE(sum(rows_in_group - 1), 0) AS extra_rows
        FROM (
            SELECT count(*) AS rows_in_group
            FROM clinical.diagnoses
            GROUP BY encounter_id, icd10_code, is_primary
            HAVING count(*) > 1
        ) AS groups
    ),
    diagnosis_counts AS (
        SELECT count(*) AS rows_total FROM clinical.diagnoses
    ),
    icd10_spellings AS (
        SELECT replace(upper(icd10_code), '.', '') AS bare_code,
               count(DISTINCT icd10_code) AS spellings
        FROM clinical.diagnoses
        GROUP BY 1
    ),
    primary_diagnoses AS (
        SELECT count(*) AS rows_total,
               count(*) FILTER (WHERE s.spellings > 1) AS rows_on_split_code
        FROM clinical.diagnoses AS d
        JOIN icd10_spellings AS s
          ON s.bare_code = replace(upper(d.icd10_code), '.', '')
        WHERE d.is_primary
    ),
    primary_multiplicity AS (
        SELECT count(*) AS encounters_with_diagnosis,
               count(*) FILTER (WHERE primaries > 1) AS encounters_multiple
        FROM (
            SELECT encounter_id, count(*) FILTER (WHERE is_primary) AS primaries
            FROM clinical.diagnoses
            GROUP BY encounter_id
        ) AS per_encounter
    ),
    encounter_counts AS (
        SELECT count(*) AS rows_total,
               count(*) FILTER (WHERE department_id IS NULL) AS department_blank,
               count(*) FILTER (WHERE discharge_date < admission_date) AS discharge_before_admission
        FROM clinical.encounters
    ),
    readmission_base AS (
        SELECT count(*) AS inpatient_rows,
               count(*) FILTER (
                   WHERE discharge_date IS NOT NULL
                     AND discharge_date >= admission_date
                     AND discharge_disposition NOT IN ('expired', 'planned_readmission')
               ) AS usable_index_discharges
        FROM clinical.encounters
        WHERE visit_type = 'inpatient'
    ),
    billing_counts AS (
        SELECT count(*) AS rows_total,
               count(*) FILTER (
                   WHERE (payment_status = 'paid' AND paid_amount = 0)
                      OR (payment_status = 'outstanding' AND paid_amount = charge_amount)
               ) AS status_contradictions,
               count(*) FILTER (WHERE paid_amount > charge_amount) AS paid_above_charge,
               count(*) FILTER (WHERE NOT EXISTS (
                   SELECT 1 FROM clinical.encounters AS e
                   WHERE e.encounter_id = b.encounter_id
               )) AS orphan_rows
        FROM clinical.billing AS b
    ),
    negative_unpaired AS (
        SELECT count(*) AS rows_unpaired
        FROM clinical.billing AS b
        WHERE b.charge_amount < 0
          AND NOT EXISTS (
              SELECT 1 FROM clinical.billing AS other
              WHERE other.encounter_id = b.encounter_id
                AND other.billing_id <> b.billing_id
                AND other.charge_amount > 0
          )
    ),
    billing_dates AS (
        SELECT count(*) AS joined_rows,
               count(*) FILTER (WHERE b.billed_at = e.admission_date) AS on_admission_date
        FROM clinical.billing AS b
        JOIN clinical.encounters AS e ON e.encounter_id = b.encounter_id
    ),
    uncovered_encounters AS (
        SELECT count(*) AS no_diagnosis_no_billing
        FROM clinical.encounters AS e
        WHERE NOT EXISTS (
                  SELECT 1 FROM clinical.diagnoses AS d WHERE d.encounter_id = e.encounter_id
              )
          AND NOT EXISTS (
                  SELECT 1 FROM clinical.billing AS b WHERE b.encounter_id = e.encounter_id
              )
    ),
    department_mismatch AS (
        SELECT count(*) AS joined_rows,
               count(*) FILTER (WHERE d.department_name <> s.specialty_name) AS mismatched
        FROM clinical.encounters AS e
        JOIN clinical.departments AS d ON d.department_id = e.department_id
        JOIN clinical.specialties AS s ON s.specialty_id = e.specialty_id
    ),
    inactive_provider AS (
        SELECT count(*) AS joined_rows,
               count(*) FILTER (WHERE NOT p.active) AS under_inactive
        FROM clinical.encounters AS e
        JOIN clinical.providers AS p ON p.provider_id = e.provider_id
    ),
    patient_anomalies AS (
        SELECT count(*) AS rows_total,
               count(*) FILTER (
                   WHERE date_of_birth > CURRENT_DATE
                      OR date_of_birth < DATE '1900-01-01'
                      OR registered_at < date_of_birth
               ) AS rows_flagged
        FROM clinical.patients
    ),
    measured AS (
        SELECT
            de.extra_rows AS dup_encounter_rows,
            dd.extra_rows AS dup_diagnosis_rows,
            dc.rows_total AS diagnosis_rows,
            pd.rows_total AS primary_rows,
            pd.rows_on_split_code AS split_primary_rows,
            pm.encounters_with_diagnosis,
            pm.encounters_multiple,
            ec.rows_total AS encounter_rows,
            ec.department_blank,
            ec.discharge_before_admission,
            rb.inpatient_rows,
            rb.usable_index_discharges,
            bc.rows_total AS billing_rows,
            bc.status_contradictions,
            bc.paid_above_charge,
            bc.orphan_rows,
            nu.rows_unpaired,
            bd.joined_rows AS billing_dated_rows,
            bd.on_admission_date,
            ue.no_diagnosis_no_billing,
            dm.joined_rows AS department_joined_rows,
            dm.mismatched,
            ip.joined_rows AS provider_joined_rows,
            ip.under_inactive,
            pa.rows_total AS patient_rows,
            pa.rows_flagged AS patient_anomalies
        FROM duplicate_encounters AS de
        CROSS JOIN duplicate_diagnoses AS dd
        CROSS JOIN diagnosis_counts AS dc
        CROSS JOIN primary_diagnoses AS pd
        CROSS JOIN primary_multiplicity AS pm
        CROSS JOIN encounter_counts AS ec
        CROSS JOIN readmission_base AS rb
        CROSS JOIN billing_counts AS bc
        CROSS JOIN negative_unpaired AS nu
        CROSS JOIN billing_dates AS bd
        CROSS JOIN uncovered_encounters AS ue
        CROSS JOIN department_mismatch AS dm
        CROSS JOIN inactive_provider AS ip
        CROSS JOIN patient_anomalies AS pa
    )
SELECT
    v.check_key,
    v.finding,
    v.measure,
    v.risk,
    v.defect_count,
    v.exposed,
    round(1000.0 * v.defect_count / nullif(v.exposed, 0), 4) AS rate_per_1000,
    v.tolerance_pct
FROM measured AS m
CROSS JOIN LATERAL (VALUES
    ('finding_01', 'payment status contradicts the amounts',
     'billing rows whose status disagrees with the amounts',
     'High', m.status_contradictions, m.billing_rows, 10.0),
    ('finding_02', 'billing date is the admission date',
     'billing rows billed on the day of admission',
     'High', m.on_admission_date, m.billing_dated_rows, 1.0),
    ('finding_03', 'one condition written two ways',
     'primary diagnoses on a code with more than one spelling',
     'High', m.split_primary_rows, m.primary_rows, 3.0),
    ('finding_04', 'readmission denominator is contestable',
     'usable inpatient index discharges',
     'High', m.usable_index_discharges, m.inpatient_rows, 2.0),
    ('finding_05a', 'duplicate encounters',
     'exact duplicate encounter rows beyond the first',
     'High', m.dup_encounter_rows, m.encounter_rows, 20.0),
    ('finding_05b', 'duplicate diagnosis rows',
     'duplicate diagnosis rows beyond the first',
     'High', m.dup_diagnosis_rows, m.diagnosis_rows, 20.0),
    ('finding_06', 'negative charges with no positive partner',
     'negative charge rows on an encounter with no positive charge',
     'Medium', m.rows_unpaired, m.billing_rows, 20.0),
    ('finding_07', 'paid above charge',
     'billing rows paid above the charge',
     'Medium', m.paid_above_charge, m.billing_rows, 10.0),
    ('finding_08', 'money that cannot be attributed',
     'billing rows with no encounter',
     'Medium', m.orphan_rows, m.billing_rows, 20.0),
    ('finding_09', 'more than one primary diagnosis',
     'encounters with two or more primary diagnoses',
     'Medium', m.encounters_multiple, m.encounters_with_diagnosis, 10.0),
    ('finding_10', 'no diagnosis and no billing',
     'encounters with neither a diagnosis nor a billing row',
     'Medium', m.no_diagnosis_no_billing, m.encounter_rows, 5.0),
    ('finding_11', 'department missing before 2025-07',
     'encounters with no department',
     'Medium', m.department_blank, m.encounter_rows, 5.0),
    ('finding_12', 'dates that run backwards',
     'encounters discharged before admission',
     'Low', m.discharge_before_admission, m.encounter_rows, 10.0),
    ('finding_13', 'patient demographics not usable as recorded',
     'patients with an impossible date of birth',
     'Low', m.patient_anomalies, m.patient_rows, 5.0),
    ('finding_14', 'department and specialty disagree',
     'encounters whose department name is not their specialty',
     'Low', m.mismatched, m.department_joined_rows, 10.0),
    ('finding_15', 'encounters under inactive providers',
     'encounters under a provider flagged inactive',
     'Low', m.under_inactive, m.provider_joined_rows, 5.0)
) AS v (check_key, finding, measure, risk, defect_count, exposed, tolerance_pct);

-- One row per scorecard run. build_status separates a measurement from the
-- baseline the gate trusts: only 'published' and 'accepted' runs are compared
-- against, so a blocked run cannot become its own baseline.
CREATE TABLE IF NOT EXISTS reporting.dq_run (
    run_id       bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    built_at     timestamptz NOT NULL DEFAULT now(),
    scale_label  text NOT NULL,
    build_schema text NOT NULL,
    outcome      text NOT NULL CHECK (outcome IN ('new', 'pass', 'drift', 'accepted')),
    build_status text NOT NULL
        CHECK (build_status IN ('pending', 'published', 'blocked', 'accepted')),
    note         text
);

CREATE TABLE IF NOT EXISTS reporting.dq_history (
    run_id        bigint NOT NULL REFERENCES reporting.dq_run (run_id),
    check_key     text NOT NULL,
    finding       text NOT NULL,
    measure       text NOT NULL,
    risk          text NOT NULL,
    defect_count  bigint NOT NULL,
    exposed       bigint NOT NULL,
    rate_per_1000 numeric(14, 4) NOT NULL,
    baseline_rate numeric(14, 4),
    delta_pct     numeric(10, 2),
    tolerance_pct numeric(8, 2) NOT NULL,
    outcome       text NOT NULL,
    PRIMARY KEY (run_id, check_key)
);

CREATE INDEX IF NOT EXISTS dq_run_scale_idx
    ON reporting.dq_run (scale_label, run_id DESC);
