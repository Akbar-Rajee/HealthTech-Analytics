SELECT
    coalesce(nullif(trim(sex), ''), '<blank>') AS sex_as_recorded,
    count(*) AS patients
FROM clinical.patients
GROUP BY coalesce(nullif(trim(sex), ''), '<blank>')
ORDER BY patients DESC;

SELECT
    count(*) AS patients,
    count(*) FILTER (WHERE date_of_birth > DATE '2026-11-30') AS born_in_the_future,
    count(*) FILTER (WHERE date_of_birth < DATE '1900-01-01') AS born_before_1900,
    count(*) FILTER (WHERE registered_at < date_of_birth) AS registered_before_birth,
    min(date_of_birth) AS earliest_birth,
    max(date_of_birth) AS latest_birth
FROM clinical.patients;
