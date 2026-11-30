SELECT
    date_trunc('month', admission_date)::date AS month,
    count(*) AS encounters,
    count(*) FILTER (WHERE department_id IS NULL) AS without_department
FROM clinical.encounters
GROUP BY date_trunc('month', admission_date)::date
ORDER BY month;

-- department_id and specialty_id are different id spaces, so the comparison
-- has to go through the names, not the keys.
SELECT
    count(*) AS with_department,
    count(*) FILTER (WHERE d.department_name <> s.specialty_name) AS department_name_differs_from_specialty
FROM clinical.encounters AS e
JOIN clinical.departments AS d ON d.department_id = e.department_id
JOIN clinical.specialties AS s ON s.specialty_id = e.specialty_id;
