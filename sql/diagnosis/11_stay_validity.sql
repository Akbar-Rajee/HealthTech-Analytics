SELECT
    visit_type,
    count(*) AS encounters,
    count(*) FILTER (WHERE discharge_date < admission_date) AS discharge_before_admission,
    count(*) FILTER (WHERE discharge_date IS NULL) AS open_stay,
    count(*) FILTER (WHERE discharge_date = admission_date) AS same_day,
    count(*) FILTER (WHERE discharge_date > admission_date) AS multi_day,
    count(*) FILTER (WHERE admission_date IS NULL) AS no_admission_date
FROM clinical.encounters
GROUP BY visit_type
ORDER BY visit_type;
