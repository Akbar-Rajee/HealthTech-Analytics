-- Record the size of the extract that was just loaded, under its scale label.
-- scripts/load_clinical.sh calls this after the load succeeds. The gate compares
-- the live count with this number and refuses an extract that does not match its
-- label, so a 1.5 million-row extract cannot be measured as `given` (ADR-005).
--
-- :label  scale label, already checked by the script for characters

BEGIN;

-- psql does not substitute :'var' inside a dollar-quoted block, so the label
-- travels through a transaction-local setting instead.
SELECT set_config('dq.label', :'label', true);

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM reporting.dq_scale
        WHERE scale_label = current_setting('dq.label')
    ) THEN
        RAISE EXCEPTION 'scale % is not registered in reporting.dq_scale',
            current_setting('dq.label');
    END IF;
END
$$;

UPDATE reporting.dq_scale
SET expected_encounters = (SELECT count(*) FROM clinical.encounters),
    recorded_at = now(),
    extract_hash = (
        SELECT md5(string_agg(
            e.encounter_id::text || ':' || e.patient_id::text || ':' ||
            e.provider_id::text || ':' || e.admission_date::text || ':' ||
            COALESCE(e.discharge_date::text, ''),
            ',' ORDER BY e.encounter_id))
        FROM clinical.encounters AS e
    )
WHERE scale_label = current_setting('dq.label');

COMMIT;

SELECT 'DQ_EXTRACT|' || scale_label || '|' || expected_encounters
       || '|' || extract_hash
       || '|' || to_char(recorded_at, 'YYYY-MM-DD HH24:MI:SS')
FROM reporting.dq_scale
WHERE scale_label = :'label';
