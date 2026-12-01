SELECT
    s.specialty_name,
    m.month,
    m.visit_type,
    m.encounters,
    m.patients
FROM reporting.mart_volume_monthly AS m
JOIN reporting.dim_specialty AS s ON s.specialty_id = m.specialty_id
ORDER BY s.specialty_name, m.month, m.visit_type;
