-- Publish the layer as views over the build schema. Run in one transaction so
-- readers move from one complete build to the next (ADR-004). Explicit column
-- lists: a view must not change shape because a build table gained a column.

CREATE OR REPLACE VIEW reporting.dim_date AS
SELECT date_key, year, month, day, day_of_week, is_weekend
FROM :"build_schema".dim_date;

CREATE OR REPLACE VIEW reporting.dim_specialty AS
SELECT specialty_id, specialty_name
FROM :"build_schema".dim_specialty;

CREATE OR REPLACE VIEW reporting.dim_department AS
SELECT department_id, department_name, hospital_id, hospital_name
FROM :"build_schema".dim_department;

CREATE OR REPLACE VIEW reporting.dim_patient AS
SELECT patient_id, sex_as_recorded, sex, date_of_birth, birth_anomaly, city, region, registered_at
FROM :"build_schema".dim_patient;

CREATE OR REPLACE VIEW reporting.dim_condition AS
SELECT condition_key, icd10_description, raw_spellings
FROM :"build_schema".dim_condition;

CREATE OR REPLACE VIEW reporting.dim_procedure AS
SELECT cpt_code, cpt_description
FROM :"build_schema".dim_procedure;

CREATE OR REPLACE VIEW reporting.dim_provider_history AS
SELECT provider_key, provider_id, department_id, specialty_id,
       valid_from, valid_to, is_current, confidence, loaded_at
FROM :"build_schema".dim_provider_history;

CREATE OR REPLACE VIEW reporting.fact_encounter AS
SELECT encounter_id, patient_id, provider_key, specialty_id, department_id,
       admission_date, discharge_date, visit_type, admission_source,
       discharge_disposition, length_of_stay_days
FROM :"build_schema".fact_encounter;

CREATE OR REPLACE VIEW reporting.fact_diagnosis AS
SELECT diagnosis_id, encounter_id, condition_key, icd10_code_raw,
       is_primary, is_designated_primary
FROM :"build_schema".fact_diagnosis;

CREATE OR REPLACE VIEW reporting.fact_procedure AS
SELECT procedure_id, encounter_id, cpt_code
FROM :"build_schema".fact_procedure;

CREATE OR REPLACE VIEW reporting.fact_billing AS
SELECT billing_id, encounter_id, charge_amount, paid_amount,
       payer_type, payment_status, billed_at, payment_state
FROM :"build_schema".fact_billing;

CREATE OR REPLACE VIEW reporting.bridge_diagnosis_procedure AS
SELECT encounter_id, diagnosis_id, procedure_id
FROM :"build_schema".bridge_diagnosis_procedure;

CREATE OR REPLACE VIEW reporting.quarantine_encounter AS
SELECT encounter_id, reason
FROM :"build_schema".quarantine_encounter;

CREATE OR REPLACE VIEW reporting.quarantine_diagnosis AS
SELECT diagnosis_id, reason
FROM :"build_schema".quarantine_diagnosis;

CREATE OR REPLACE VIEW reporting.quarantine_billing AS
SELECT billing_id, reason
FROM :"build_schema".quarantine_billing;

CREATE OR REPLACE VIEW reporting.mart_volume_monthly AS
SELECT month, specialty_id, visit_type, encounters, patients
FROM :"build_schema".mart_volume_monthly;

CREATE OR REPLACE VIEW reporting.mart_condition_procedure AS
SELECT month, specialty_id, condition_key, cpt_code, encounters
FROM :"build_schema".mart_condition_procedure;

CREATE OR REPLACE VIEW reporting.mart_readmission AS
SELECT month, specialty_id, index_stays, readmissions, rate_pct,
       index_stays_sensitivity, readmissions_sensitivity, rate_sensitivity_pct
FROM :"build_schema".mart_readmission;

CREATE OR REPLACE VIEW reporting.mart_revenue_monthly AS
SELECT month, specialty_id, charged_total, paid_total, outstanding,
       negative_charge_paid, overpayment_excess, net
FROM :"build_schema".mart_revenue_monthly;
