SELECT
    count(*) AS billing_rows_without_encounter,
    round(sum(b.charge_amount), 2) AS charged,
    round(sum(b.paid_amount), 2) AS paid
FROM clinical.billing AS b
WHERE NOT EXISTS (
    SELECT 1
    FROM clinical.encounters AS e
    WHERE e.encounter_id = b.encounter_id
);
