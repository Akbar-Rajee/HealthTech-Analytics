SELECT
    sp.specialty_name,
    date_trunc('month', e.admission_date)::date AS month,
    e.visit_type,
    count(*) AS encounters,
    count(DISTINCT e.patient_id) AS patients
FROM clinical.encounters AS e
JOIN clinical.specialties AS sp
    ON sp.specialty_id = e.specialty_id
GROUP BY sp.specialty_name, month, e.visit_type
ORDER BY sp.specialty_name, month, e.visit_type;
