-- Independent answer for q4: the same revenue question recomputed from the
-- clinical tables. The documented exclusions carried over are the exact
-- duplicate encounters (lowest id kept) and billing rows whose encounter is
-- not in the facts (orphans and duplicates of a quarantined encounter).
-- Grouped by admission month, the same month basis the layer uses because
-- billed_at is the admission date (finding 2).
-- Reads clinical.* only, so it does not depend on the layer's facts or marts.

WITH ranked AS (
    SELECT
        encounter_id,
        specialty_id,
        admission_date,
        row_number() OVER (
            PARTITION BY patient_id, provider_id, department_id, visit_type,
                         admission_date, discharge_date, admission_source,
                         discharge_disposition, specialty_id
            ORDER BY encounter_id
        ) AS rn
    FROM clinical.encounters
)
SELECT
    COALESCE(sp.specialty_name, 'Unknown') AS specialty_name,
    date_trunc('month', e.admission_date)::date AS month,
    sum(b.paid_amount) AS paid,
    sum(b.charge_amount) AS charged,
    sum(GREATEST(b.charge_amount - b.paid_amount, 0)) AS outstanding,
    sum(b.paid_amount) FILTER (WHERE b.charge_amount < 0) AS negative_charge_paid,
    sum(GREATEST(b.paid_amount - b.charge_amount, 0)) AS overpayment_excess,
    sum(b.paid_amount) AS net
FROM clinical.billing AS b
JOIN ranked AS e ON e.encounter_id = b.encounter_id AND e.rn = 1
JOIN clinical.specialties AS sp ON sp.specialty_id = e.specialty_id
GROUP BY 1, 2
ORDER BY 1, 2;
