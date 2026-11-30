SELECT
    sp.specialty_name,
    date_trunc('month', b.billed_at)::date AS month,
    sum(b.paid_amount) AS paid,
    sum(b.charge_amount) AS charged,
    sum(b.charge_amount - b.paid_amount) AS unpaid
FROM clinical.billing AS b
JOIN clinical.encounters AS e
    ON e.encounter_id = b.encounter_id
JOIN clinical.specialties AS sp
    ON sp.specialty_id = e.specialty_id
GROUP BY sp.specialty_name, month
ORDER BY sp.specialty_name, month;
