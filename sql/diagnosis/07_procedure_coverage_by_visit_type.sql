SELECT
    e.visit_type,
    count(*) AS encounters,
    count(*) FILTER (WHERE p.encounter_id IS NULL) AS without_procedure,
    round(100.0 * count(*) FILTER (WHERE p.encounter_id IS NULL) / count(*), 1) AS without_procedure_pct
FROM clinical.encounters AS e
LEFT JOIN (SELECT DISTINCT encounter_id FROM clinical.procedures) AS p
    ON p.encounter_id = e.encounter_id
GROUP BY e.visit_type
ORDER BY e.visit_type;
