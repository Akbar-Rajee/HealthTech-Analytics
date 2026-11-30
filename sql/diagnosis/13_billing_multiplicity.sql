WITH per_encounter AS (
    SELECT
        encounter_id,
        count(*) AS rows_per_encounter,
        sum(paid_amount) AS paid
    FROM clinical.billing
    GROUP BY encounter_id
)
SELECT
    count(*) FILTER (WHERE rows_per_encounter > 1) AS encounters_with_multiple_billing_rows,
    sum(rows_per_encounter) FILTER (WHERE rows_per_encounter > 1) AS billing_rows_in_those,
    round(sum(paid) FILTER (WHERE rows_per_encounter > 1), 2) AS paid_in_those,
    (SELECT round(sum(paid_amount), 2) FROM clinical.billing) AS paid_all_rows,
    max(rows_per_encounter) AS most_rows_on_one_encounter
FROM per_encounter;
