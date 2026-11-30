SELECT
    payment_status,
    count(*) AS rows,
    count(*) FILTER (WHERE paid_amount = 0) AS paid_zero,
    count(*) FILTER (WHERE paid_amount > 0 AND paid_amount < charge_amount) AS paid_part_of_charge,
    count(*) FILTER (WHERE paid_amount = charge_amount) AS paid_whole_charge,
    count(*) FILTER (WHERE paid_amount > charge_amount) AS paid_above_charge,
    round(sum(charge_amount), 2) AS charged,
    round(sum(paid_amount), 2) AS paid
FROM clinical.billing
GROUP BY payment_status
ORDER BY payment_status;
