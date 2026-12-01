-- Fail the build if the layer does not tie back to the extract. Any exception
-- stops psql (ON_ERROR_STOP) and the published views are left on the previous
-- build (ADR-004).

SET myapp.build_schema = :'build_schema';

DO $$
DECLARE
    target     text := current_setting('myapp.build_schema');
    got        bigint;
    want       bigint;
BEGIN
    EXECUTE format('SELECT count(*) FROM %I.fact_encounter', target) INTO got;
    EXECUTE format(
        'SELECT count(*) FROM clinical.encounters AS e
         WHERE NOT EXISTS (SELECT 1 FROM %I.quarantine_encounter AS q
                           WHERE q.encounter_id = e.encounter_id)', target) INTO want;
    IF got <> want THEN
        RAISE EXCEPTION 'fact_encounter has %, expected %', got, want;
    END IF;

    EXECUTE format('SELECT count(*) FROM %I.fact_diagnosis', target) INTO got;
    EXECUTE format(
        'SELECT count(*) FROM clinical.diagnoses AS d
         JOIN %I.fact_encounter AS e ON e.encounter_id = d.encounter_id
         WHERE NOT EXISTS (SELECT 1 FROM %I.quarantine_diagnosis AS q
                           WHERE q.diagnosis_id = d.diagnosis_id)', target, target) INTO want;
    IF got <> want THEN
        RAISE EXCEPTION 'fact_diagnosis has %, expected %', got, want;
    END IF;

    EXECUTE format('SELECT count(*) FROM %I.fact_procedure', target) INTO got;
    EXECUTE format(
        'SELECT count(*) FROM clinical.procedures AS p
         JOIN %I.fact_encounter AS e ON e.encounter_id = p.encounter_id', target) INTO want;
    IF got <> want THEN
        RAISE EXCEPTION 'fact_procedure has %, expected %', got, want;
    END IF;

    EXECUTE format('SELECT count(*) FROM %I.fact_billing', target) INTO got;
    EXECUTE format(
        'SELECT count(*) FROM clinical.billing AS b
         JOIN %I.fact_encounter AS e ON e.encounter_id = b.encounter_id', target) INTO want;
    IF got <> want THEN
        RAISE EXCEPTION 'fact_billing has %, expected %', got, want;
    END IF;

    EXECUTE format('SELECT count(*) FROM %I.bridge_diagnosis_procedure', target) INTO got;
    EXECUTE format(
        'SELECT count(*) FROM %I.fact_diagnosis AS d
         JOIN %I.fact_procedure AS p ON p.encounter_id = d.encounter_id
         WHERE d.is_designated_primary', target, target) INTO want;
    IF got <> want THEN
        RAISE EXCEPTION 'bridge has %, expected %', got, want;
    END IF;

    EXECUTE format(
        'SELECT COALESCE(sum(index_stays), 0) FROM %I.mart_readmission', target) INTO got;
    EXECUTE format(
        'SELECT count(*) FROM %I.fact_encounter
         WHERE visit_type = ''inpatient''
           AND discharge_date IS NOT NULL
           AND discharge_date >= admission_date
           AND discharge_disposition NOT IN (''expired'', ''planned_readmission'')
           AND discharge_disposition <> ''transferred''', target) INTO want;
    IF got <> want THEN
        RAISE EXCEPTION 'readmission index % , expected %', got, want;
    END IF;

    EXECUTE format(
        'SELECT count(*) FROM (SELECT provider_id FROM %I.dim_provider_history
                               WHERE is_current GROUP BY provider_id
                               HAVING count(*) <> 1) AS bad', target) INTO got;
    IF got <> 0 THEN
        RAISE EXCEPTION '% providers have more than one current version', got;
    END IF;

    EXECUTE format(
        'SELECT count(*) FROM clinical.providers AS p
         WHERE NOT EXISTS (SELECT 1 FROM %I.dim_provider_history AS h
                           WHERE h.provider_id = p.provider_id AND h.is_current)', target)
        INTO got;
    IF got <> 0 THEN
        RAISE EXCEPTION '% providers have no current version', got;
    END IF;

    EXECUTE format(
        'SELECT sum(paid_total) FROM %I.mart_revenue_monthly', target) INTO got;
    EXECUTE format('SELECT sum(paid_amount) FROM %I.fact_billing', target) INTO want;
    IF got <> want THEN
        RAISE EXCEPTION 'revenue mart paid % does not tie to billing %', got, want;
    END IF;

    RAISE NOTICE 'validation passed for %', target;
END $$;
