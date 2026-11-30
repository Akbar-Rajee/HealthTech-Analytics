WITH per_month AS (
    SELECT
        date_trunc('month', admission_date)::date AS month,
        count(*) AS encounters
    FROM clinical.encounters
    GROUP BY date_trunc('month', admission_date)::date
)
SELECT
    min(month) AS first_month,
    max(month) AS last_month,
    count(*) AS months_present,
    min(encounters) AS smallest_month,
    round(avg(encounters)) AS average_month,
    max(encounters) AS largest_month
FROM per_month;
