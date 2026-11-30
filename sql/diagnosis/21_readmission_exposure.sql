SELECT
    count(*) AS inpatient_encounters,
    count(*) FILTER (WHERE discharge_date IS NULL) AS open_no_discharge,
    count(*) FILTER (WHERE discharge_date < admission_date) AS discharge_before_admission,
    count(*) FILTER (WHERE discharge_disposition = 'expired') AS died,
    count(*) FILTER (WHERE discharge_disposition = 'planned_readmission') AS planned,
    count(*) FILTER (WHERE discharge_disposition = 'transferred') AS transferred,
    count(*) FILTER (WHERE discharge_disposition = 'against_advice') AS left_against_advice,
    count(*) FILTER (
        WHERE discharge_date IS NOT NULL
          AND discharge_date >= admission_date
          AND discharge_disposition NOT IN ('expired', 'planned_readmission')
    ) AS usable_index_discharges
FROM clinical.encounters
WHERE visit_type = 'inpatient';
