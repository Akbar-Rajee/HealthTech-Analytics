-- Design inputs for ADR-001 to ADR-004. Two counts are not in the Phase 2
-- findings: how large the diagnosis-procedure bridge becomes under each pairing
-- rule, and how much provider-department attribution would move if the current
-- provider record were applied to past encounters.
\pset footer off

-- Bridge size. A bridge row is one encounter paired with one diagnosis and one
-- procedure. Under the one-designated-primary rule every encounter with at least
-- one primary and one procedure contributes one row per procedure; pairing every
-- primary multiplies rows on the 1,515 encounters that have more than one.
WITH prim AS (
    SELECT encounter_id, count(*) AS prims
    FROM clinical.diagnoses
    WHERE is_primary
    GROUP BY encounter_id
),
proc AS (
    SELECT encounter_id, count(*) AS procs
    FROM clinical.procedures
    GROUP BY encounter_id
)
SELECT
    count(*) AS encounters_with_primary_and_proc,
    sum(proc.procs) AS bridge_rows_one_primary,
    sum(proc.procs * prim.prims) AS bridge_rows_every_primary,
    sum(proc.procs * prim.prims) - sum(proc.procs) AS rows_added_by_every_primary
FROM prim
JOIN proc ON proc.encounter_id = prim.encounter_id;

-- Provider history exposure: encounters whose own department differs from the
-- provider's current department, and the same for specialty.
SELECT
    count(*) AS encounters,
    count(*) FILTER (WHERE e.department_id IS NOT NULL) AS with_department,
    count(*) FILTER (WHERE e.department_id IS NOT NULL
                      AND e.department_id <> p.department_id) AS dept_differs_from_provider_current,
    count(*) FILTER (WHERE e.specialty_id <> p.specialty_id) AS specialty_differs_from_provider
FROM clinical.encounters AS e
JOIN clinical.providers AS p ON p.provider_id = e.provider_id;

-- How many providers appear in more than one encounter department, which a
-- single current department cannot represent.
SELECT
    count(*) AS providers,
    count(*) FILTER (WHERE depts > 1) AS providers_with_multiple_encounter_departments
FROM (
    SELECT p.provider_id, count(DISTINCT e.department_id) AS depts
    FROM clinical.providers AS p
    JOIN clinical.encounters AS e ON e.provider_id = p.provider_id
    WHERE e.department_id IS NOT NULL
    GROUP BY p.provider_id
) AS s;
