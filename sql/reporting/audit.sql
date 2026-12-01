-- Account for every extract row the layer did not keep. Read-only; run after
-- the build by build_reporting.sh, which appends the output to
-- results/reporting/build.log. The rows must balance:
--   encounters_loaded = encounters_quarantined + encounters_in_fact
--   diagnoses_loaded  = diagnoses_on_quarantined + diagnoses_duplicate_rows + diagnoses_in_fact
--   procedures_loaded = procedures_on_quarantined + procedures_in_fact
--   billing_loaded    = billing_quarantined_orphan + billing_quarantined_duplicate + billing_in_fact
--   billing_paid_loaded = billing_paid_quarantined + billing_paid_in_fact

SELECT metric, value
FROM (VALUES
    (1,  'encounters_loaded',
         (SELECT count(*)::text FROM clinical.encounters)),
    (2,  'encounters_quarantined',
         (SELECT count(*)::text FROM :"build_schema".quarantine_encounter)),
    (3,  'encounters_quarantined_groups',
         (SELECT count(*)::text FROM (
              SELECT 1 FROM clinical.encounters
              GROUP BY patient_id, provider_id, department_id, visit_type,
                       admission_date, discharge_date, admission_source,
                       discharge_disposition, specialty_id
              HAVING count(*) > 1) AS g)),
    (4,  'encounters_in_fact',
         (SELECT count(*)::text FROM :"build_schema".fact_encounter)),
    (5,  'diagnoses_loaded',
         (SELECT count(*)::text FROM clinical.diagnoses)),
    (6,  'diagnoses_on_quarantined',
         (SELECT count(*)::text FROM clinical.diagnoses AS d
          JOIN :"build_schema".quarantine_encounter AS q USING (encounter_id))),
    (7,  'diagnoses_duplicate_rows',
         (SELECT count(*)::text FROM :"build_schema".quarantine_diagnosis)),
    (8,  'diagnoses_in_fact',
         (SELECT count(*)::text FROM :"build_schema".fact_diagnosis)),
    (9,  'procedures_loaded',
         (SELECT count(*)::text FROM clinical.procedures)),
    (10, 'procedures_on_quarantined',
         (SELECT count(*)::text FROM clinical.procedures AS p
          JOIN :"build_schema".quarantine_encounter AS q USING (encounter_id))),
    (11, 'procedures_in_fact',
         (SELECT count(*)::text FROM :"build_schema".fact_procedure)),
    (12, 'billing_loaded',
         (SELECT count(*)::text FROM clinical.billing)),
    (13, 'billing_quarantined_orphan',
         (SELECT count(*)::text FROM :"build_schema".quarantine_billing
          WHERE reason = 'orphan_encounter')),
    (14, 'billing_quarantined_duplicate',
         (SELECT count(*)::text FROM :"build_schema".quarantine_billing
          WHERE reason = 'duplicate_encounter')),
    (15, 'billing_in_fact',
         (SELECT count(*)::text FROM :"build_schema".fact_billing)),
    (16, 'billing_paid_loaded',
         (SELECT sum(paid_amount)::text FROM clinical.billing)),
    (17, 'billing_paid_quarantined',
         (SELECT sum(b.paid_amount)::text FROM clinical.billing AS b
          WHERE NOT EXISTS (
              SELECT 1 FROM :"build_schema".fact_encounter AS e
              WHERE e.encounter_id = b.encounter_id))),
    (18, 'billing_paid_in_fact',
         (SELECT sum(paid_amount)::text FROM :"build_schema".fact_billing)),
    (19, 'revenue_mart_paid',
         (SELECT sum(paid_total)::text FROM :"build_schema".mart_revenue_monthly)),
    (20, 'volume_rows',
         (SELECT count(*)::text FROM :"build_schema".mart_volume_monthly)),
    (21, 'volume_months',
         (SELECT count(DISTINCT month)::text FROM :"build_schema".mart_volume_monthly)),
    (22, 'volume_specialties',
         (SELECT count(DISTINCT specialty_id)::text FROM :"build_schema".mart_volume_monthly)),
    (23, 'volume_visit_types',
         (SELECT count(DISTINCT visit_type)::text FROM :"build_schema".mart_volume_monthly)),
    (24, 'provider_versions',
         (SELECT count(*)::text FROM :"build_schema".dim_provider_history)),
    (25, 'provider_versions_reconstructed',
         (SELECT count(*)::text FROM :"build_schema".dim_provider_history
          WHERE confidence = 'reconstructed')),
    (26, 'provider_versions_observed',
         (SELECT count(*)::text FROM :"build_schema".dim_provider_history
          WHERE confidence = 'observed')),
    (27, 'provider_current_versions',
         (SELECT count(*)::text FROM :"build_schema".dim_provider_history WHERE is_current)),
    (28, 'providers_loaded',
         (SELECT count(*)::text FROM clinical.providers))
) AS audit (ord, metric, value)
ORDER BY ord;
