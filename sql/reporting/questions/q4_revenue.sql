SELECT
    s.specialty_name,
    m.month,
    m.paid_total AS paid,
    m.charged_total AS charged,
    m.outstanding,
    m.negative_charge_paid,
    m.overpayment_excess,
    m.net
FROM reporting.mart_revenue_monthly AS m
JOIN reporting.dim_specialty AS s ON s.specialty_id = m.specialty_id
ORDER BY s.specialty_name, m.month;
