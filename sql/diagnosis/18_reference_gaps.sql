-- Three independent NOT EXISTS passes, each rescanning the referenced table.
-- Fine for a one-off audit; repeated runs at scale would consolidate them into
-- a single grouped join per relationship.
SELECT
    (SELECT count(*)
     FROM clinical.encounters AS e
     WHERE NOT EXISTS (SELECT 1 FROM clinical.patients AS p WHERE p.patient_id = e.patient_id)) AS encounters_with_unknown_patient,
    (SELECT count(*)
     FROM clinical.encounters AS e
     WHERE NOT EXISTS (SELECT 1 FROM clinical.providers AS p WHERE p.provider_id = e.provider_id)) AS encounters_with_unknown_provider,
    (SELECT count(*)
     FROM clinical.procedures AS pr
     WHERE NOT EXISTS (SELECT 1 FROM clinical.providers AS p WHERE p.provider_id = pr.provider_id)) AS procedures_with_unknown_provider;
