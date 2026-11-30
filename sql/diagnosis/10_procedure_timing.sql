SELECT
    count(*) AS procedure_rows,
    count(*) FILTER (WHERE p.performed_at < e.admission_date) AS before_admission,
    count(*) FILTER (WHERE e.discharge_date IS NOT NULL AND p.performed_at > e.discharge_date) AS after_discharge,
    count(*) FILTER (WHERE p.performed_at IS NULL) AS undated
FROM clinical.procedures AS p
JOIN clinical.encounters AS e
    ON e.encounter_id = p.encounter_id;
