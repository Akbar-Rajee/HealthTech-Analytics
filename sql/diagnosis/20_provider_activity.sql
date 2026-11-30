SELECT
    count(*) AS providers,
    count(*) FILTER (WHERE NOT active) AS inactive,
    (SELECT count(*)
     FROM clinical.encounters AS e
     JOIN clinical.providers AS p ON p.provider_id = e.provider_id
     WHERE NOT p.active) AS encounters_under_inactive_provider,
    (SELECT count(*)
     FROM clinical.encounters AS e
     JOIN clinical.providers AS p ON p.provider_id = e.provider_id
     WHERE e.admission_date < p.hired_at) AS encounters_before_provider_hire,
    (SELECT count(*)
     FROM clinical.providers AS p
     JOIN clinical.departments AS d ON d.department_id = p.department_id
     JOIN clinical.specialties AS s ON s.specialty_id = p.specialty_id
     WHERE d.department_name <> s.specialty_name) AS department_name_differs_from_specialty
FROM clinical.providers;
