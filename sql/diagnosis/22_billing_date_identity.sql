SELECT
    count(*) AS billing_rows_with_encounter,
    count(*) FILTER (WHERE b.billed_at = e.admission_date) AS billed_on_admission_date,
    count(*) FILTER (WHERE b.billed_at <> e.admission_date) AS billed_on_another_date
FROM clinical.billing AS b
JOIN clinical.encounters AS e
    ON e.encounter_id = b.encounter_id;
