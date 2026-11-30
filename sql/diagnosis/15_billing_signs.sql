SELECT
    'negative charge' AS anomaly,
    count(*) AS rows,
    round(sum(charge_amount), 2) AS amount
FROM clinical.billing
WHERE charge_amount < 0

UNION ALL

SELECT
    'paid above charge',
    count(*),
    round(sum(paid_amount - charge_amount), 2)
FROM clinical.billing
WHERE paid_amount > charge_amount;

SELECT
    payer_type,
    payment_status,
    count(*) AS rows,
    round(sum(charge_amount), 2) AS charged,
    round(sum(paid_amount), 2) AS paid
FROM clinical.billing
WHERE charge_amount < 0
GROUP BY payer_type, payment_status
ORDER BY rows DESC;
