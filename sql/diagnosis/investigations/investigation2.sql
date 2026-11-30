-- Does billed_at carry any information of its own?
SELECT
    count(*) AS billing_rows,
    count(*) FILTER (WHERE b.billed_at = e.admission_date) AS billed_on_admission_date,
    count(*) FILTER (WHERE b.billed_at <> e.admission_date) AS billed_on_other_date
FROM clinical.billing AS b
JOIN clinical.encounters AS e ON e.encounter_id = b.encounter_id;

-- How large are the overpayments, in cedis?
SELECT
    count(*) AS rows,
    round(min(paid_amount - charge_amount)::numeric, 2) AS smallest,
    round(percentile_cont(0.5) WITHIN GROUP (ORDER BY (paid_amount - charge_amount)::numeric)::numeric, 2) AS median,
    round(max(paid_amount - charge_amount)::numeric, 2) AS largest,
    round(sum(paid_amount - charge_amount)::numeric, 2) AS total
FROM clinical.billing
WHERE paid_amount > charge_amount;

-- Providers whose department name differs from their own specialty name.
SELECT
    count(*) AS providers,
    count(*) FILTER (WHERE d.department_name <> s.specialty_name) AS department_name_differs
FROM clinical.providers AS p
JOIN clinical.departments AS d ON d.department_id = p.department_id
JOIN clinical.specialties AS s ON s.specialty_id = p.specialty_id;

-- One department name can belong to several hospitals; check how names map.
SELECT
    d.department_name,
    count(*) AS department_rows,
    count(DISTINCT d.hospital_id) AS hospitals
FROM clinical.departments AS d
GROUP BY d.department_name
ORDER BY d.department_name;

-- Do the 175 billed-after-discharge rows come from negative stays?
SELECT
    count(*) AS rows,
    count(*) FILTER (WHERE e.discharge_date < e.admission_date) AS negative_stay,
    count(*) FILTER (WHERE e.discharge_date = e.admission_date) AS same_day_stay
FROM clinical.billing AS b
JOIN clinical.encounters AS e ON e.encounter_id = b.encounter_id
WHERE e.discharge_date IS NOT NULL
  AND b.billed_at > e.discharge_date;
