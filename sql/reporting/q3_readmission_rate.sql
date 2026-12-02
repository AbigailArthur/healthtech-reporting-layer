SELECT specialty_name, literal_discharges, literal_readmissions, literal_rate_pct,
       refined_discharges, refined_readmissions, refined_rate_pct
FROM reporting.v_readmission_rate
ORDER BY refined_rate_pct DESC, specialty_name;
