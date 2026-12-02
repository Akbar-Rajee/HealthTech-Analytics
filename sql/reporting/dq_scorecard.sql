-- Measure this extract, compare it with the last accepted run at the same scale,
-- and write the run and its per-check rows. scripts/scorecard.sh supplies the
-- variables and turns an outcome of drift into a failed build.
--
-- :label         scale label the extract was loaded as (given, x3.6, x10.8)
-- :build_schema  schema this run is about to build into
-- :accept        yes re-baselines on this run after a reviewed source change
-- :note          free text recorded with the run

BEGIN;

-- Parallel hash joins over the extract ask the container for shared memory
-- segments, and a small /dev/shm fails the run with "could not resize shared
-- memory segment". Sixteen scans single-threaded take seconds, so the scorecard
-- opts out of parallelism rather than depending on the host's shared memory.
SET LOCAL max_parallel_workers_per_gather = 0;

-- The script refuses an unregistered label before it gets here. This check
-- fails the same way, so a direct psql call cannot measure a scale that has no
-- history and come back with sixteen 'new' checks that pass. The label travels
-- through a transaction-local setting because psql does not substitute :'var'
-- inside a dollar-quoted block.
SELECT set_config('dq.label', :'label', true);

DO $$
DECLARE
    expected bigint;
    actual bigint;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM reporting.dq_scale
        WHERE scale_label = current_setting('dq.label')
    ) THEN
        RAISE EXCEPTION 'scale % is not registered in reporting.dq_scale',
            current_setting('dq.label');
    END IF;

    SELECT expected_encounters INTO expected
    FROM reporting.dq_scale
    WHERE scale_label = current_setting('dq.label');
    SELECT count(*) INTO actual FROM clinical.encounters;

    IF expected IS NULL THEN
        RAISE EXCEPTION 'no load recorded for scale %', current_setting('dq.label');
    END IF;
    IF expected <> actual THEN
        RAISE EXCEPTION
            'the extract holds % encounters but scale % was loaded with %',
            actual, current_setting('dq.label'), expected;
    END IF;

    IF (SELECT extract_hash FROM reporting.dq_scale
        WHERE scale_label = current_setting('dq.label')) IS NULL THEN
        RAISE EXCEPTION 'no extract hash recorded for scale %', current_setting('dq.label');
    END IF;
    IF (SELECT extract_hash FROM reporting.dq_scale
        WHERE scale_label = current_setting('dq.label')) <> (
            SELECT md5(string_agg(
                e.encounter_id::text || ':' || e.patient_id::text || ':' ||
                e.provider_id::text || ':' || e.admission_date::text || ':' ||
                COALESCE(e.discharge_date::text, ''),
                ',' ORDER BY e.encounter_id))
            FROM clinical.encounters AS e) THEN
        RAISE EXCEPTION 'the extract content does not match scale %', current_setting('dq.label');
    END IF;
END
$$;

CREATE TEMP TABLE dq_assessed ON COMMIT DROP AS
WITH rated AS (
    SELECT
        c.check_key,
        c.finding,
        c.measure,
        c.risk,
        c.defect_count,
        c.exposed,
        c.rate_per_1000,
        c.tolerance_pct
    FROM reporting.dq_check AS c
),
baseline AS (
    SELECT DISTINCT ON (h.check_key) h.check_key, h.rate_per_1000
    FROM reporting.dq_history AS h
    JOIN reporting.dq_run AS r ON r.run_id = h.run_id
    WHERE r.scale_label = :'label'
      AND r.build_status IN ('published', 'accepted')
    ORDER BY h.check_key, h.run_id DESC
)
SELECT
    r.check_key,
    r.finding,
    r.measure,
    r.risk,
    r.defect_count,
    r.exposed,
    r.rate_per_1000,
    b.rate_per_1000 AS baseline_rate,
    CASE
        WHEN b.rate_per_1000 IS NULL THEN NULL
        ELSE round(100.0 * (r.rate_per_1000 - b.rate_per_1000) / b.rate_per_1000, 2)
    END AS delta_pct,
    r.tolerance_pct,
    CASE
        WHEN :'accept' = 'yes' THEN 'accepted'
        WHEN b.rate_per_1000 IS NULL THEN 'new'
        WHEN b.rate_per_1000 = 0 AND r.rate_per_1000 > 0 THEN 'drift'
        WHEN b.rate_per_1000 = 0 THEN 'pass'
        WHEN abs(100.0 * (r.rate_per_1000 - b.rate_per_1000) / b.rate_per_1000)
             > r.tolerance_pct THEN 'drift'
        ELSE 'pass'
    END AS outcome
FROM rated AS r
LEFT JOIN baseline AS b ON b.check_key = r.check_key;

INSERT INTO reporting.dq_run (scale_label, build_schema, outcome, build_status, note)
SELECT
    :'label',
    :'build_schema',
    CASE
        WHEN :'accept' = 'yes' THEN 'accepted'
        WHEN count(*) FILTER (WHERE outcome = 'drift') > 0 THEN 'drift'
        WHEN count(*) FILTER (WHERE outcome = 'new') = count(*) THEN 'new'
        ELSE 'pass'
    END,
    CASE
        WHEN :'accept' = 'yes' THEN 'accepted'
        WHEN count(*) FILTER (WHERE outcome = 'drift') > 0 THEN 'blocked'
        ELSE 'pending'
    END,
    nullif(:'note', '')
FROM dq_assessed;

INSERT INTO reporting.dq_history (
    run_id, check_key, finding, measure, risk, defect_count, exposed,
    rate_per_1000, baseline_rate, delta_pct, tolerance_pct, outcome
)
SELECT
    currval(pg_get_serial_sequence('reporting.dq_run', 'run_id')),
    a.check_key,
    a.finding,
    a.measure,
    a.risk,
    a.defect_count,
    a.exposed,
    a.rate_per_1000,
    a.baseline_rate,
    a.delta_pct,
    a.tolerance_pct,
    a.outcome
FROM dq_assessed AS a;

COMMIT;

SELECT
    check_key,
    finding,
    defect_count,
    exposed,
    rate_per_1000,
    baseline_rate,
    delta_pct,
    tolerance_pct,
    outcome
FROM reporting.dq_history
WHERE run_id = currval(pg_get_serial_sequence('reporting.dq_run', 'run_id'))
ORDER BY check_key;

SELECT 'DQ_RUN|' || currval(pg_get_serial_sequence('reporting.dq_run', 'run_id'));

SELECT 'DQ_OUTCOME|'
       || (SELECT outcome FROM reporting.dq_run
           WHERE run_id = currval(pg_get_serial_sequence('reporting.dq_run', 'run_id')))
       || '|'
       || (SELECT count(*) FROM reporting.dq_history
           WHERE run_id = currval(pg_get_serial_sequence('reporting.dq_run', 'run_id'))
             AND outcome = 'drift');
