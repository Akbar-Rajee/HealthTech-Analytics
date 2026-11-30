SELECT
    count(*) AS negative_charge_rows,
    count(DISTINCT b.encounter_id) AS encounters,
    round(sum(b.charge_amount), 2) AS charged,
    round(sum(b.paid_amount), 2) AS paid,
    count(*) FILTER (WHERE EXISTS (
        SELECT 1
        FROM clinical.billing AS other
        WHERE other.encounter_id = b.encounter_id
          AND other.billing_id <> b.billing_id
          AND other.charge_amount > 0
    )) AS rows_whose_encounter_has_a_positive_charge
FROM clinical.billing AS b
WHERE b.charge_amount < 0;
