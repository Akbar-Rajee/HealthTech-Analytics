SELECT
    count(*) AS billing_rows_with_encounter,
    count(*) FILTER (WHERE b.billed_at < e.admission_date) AS billed_before_admission,
    count(*) FILTER (WHERE e.discharge_date IS NOT NULL AND b.billed_at > e.discharge_date) AS billed_after_discharge,
    min((b.billed_at - e.admission_date)::int) AS fewest_days_from_admission,
    max((b.billed_at - e.admission_date)::int) AS most_days_from_admission
FROM clinical.billing AS b
JOIN clinical.encounters AS e
    ON e.encounter_id = b.encounter_id;
