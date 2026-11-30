SELECT
    count(*) AS encounters,
    count(*) FILTER (WHERE d.encounter_id IS NULL) AS without_diagnosis,
    count(*) FILTER (WHERE p.encounter_id IS NULL) AS without_procedure,
    count(*) FILTER (WHERE b.encounter_id IS NULL) AS without_billing,
    count(*) FILTER (WHERE d.encounter_id IS NULL AND b.encounter_id IS NULL) AS without_diagnosis_or_billing
FROM clinical.encounters AS e
LEFT JOIN (SELECT DISTINCT encounter_id FROM clinical.diagnoses) AS d
    ON d.encounter_id = e.encounter_id
LEFT JOIN (SELECT DISTINCT encounter_id FROM clinical.procedures) AS p
    ON p.encounter_id = e.encounter_id
LEFT JOIN (SELECT DISTINCT encounter_id FROM clinical.billing) AS b
    ON b.encounter_id = e.encounter_id;
