SELECT
    count(*) AS diagnosis_rows,
    count(*) FILTER (WHERE d.diagnosed_at < e.admission_date) AS before_admission,
    count(*) FILTER (WHERE e.discharge_date IS NOT NULL AND d.diagnosed_at > e.discharge_date) AS after_discharge,
    count(*) FILTER (WHERE d.diagnosed_at IS NULL) AS undated
FROM clinical.diagnoses AS d
JOIN clinical.encounters AS e
    ON e.encounter_id = d.encounter_id;
