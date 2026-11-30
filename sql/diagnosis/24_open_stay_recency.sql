SELECT
    count(*) AS open_inpatient_stays,
    count(*) FILTER (WHERE admission_date < DATE '2026-08-01') AS admitted_before_the_final_month,
    min(admission_date) AS earliest_open_admission,
    max(admission_date) AS latest_open_admission
FROM clinical.encounters
WHERE visit_type = 'inpatient'
  AND discharge_date IS NULL;
