SELECT
    s.specialty_name,
    sum(m.index_stays) AS index_stays,
    sum(m.readmissions) AS readmissions,
    round(100.0 * sum(m.readmissions) / nullif(sum(m.index_stays), 0), 2) AS readmission_rate_pct,
    sum(m.index_stays_sensitivity) AS index_stays_including_transfers,
    sum(m.readmissions_sensitivity) AS readmissions_including_transfers,
    round(100.0 * sum(m.readmissions_sensitivity)
          / nullif(sum(m.index_stays_sensitivity), 0), 2) AS rate_including_transfers_pct
FROM reporting.mart_readmission AS m
JOIN reporting.dim_specialty AS s ON s.specialty_id = m.specialty_id
GROUP BY s.specialty_name
ORDER BY readmission_rate_pct DESC;
