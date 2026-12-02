WITH extract_end AS (
    SELECT max(admission_date) AS last_date FROM clinical.encounters
),
all_encounters AS (
    SELECT encounter_id, specialty_id, visit_type, admission_date, discharge_date,
           discharge_disposition,
           lead(admission_date) OVER (PARTITION BY patient_id
                                      ORDER BY admission_date, encounter_id) AS next_any_admission
    FROM clinical.encounters
),
inpatient_stays AS (
    SELECT encounter_id,
           lead(admission_date) OVER (PARTITION BY patient_id
                                      ORDER BY admission_date, encounter_id) AS next_inpatient_admission
    FROM clinical.encounters
    WHERE visit_type = 'inpatient'
),
classified AS (
    SELECT a.specialty_id,
           a.discharge_date IS NOT NULL AS literal_index,
           a.next_any_admission BETWEEN a.discharge_date AND a.discharge_date + 30 AS literal_readmitted,
           a.visit_type = 'inpatient'
             AND a.discharge_date >= a.admission_date
             AND a.discharge_disposition NOT IN ('expired', 'transferred', 'against_advice')
             AND a.discharge_date <= x.last_date - 30 AS refined_index,
           i.next_inpatient_admission BETWEEN a.discharge_date AND a.discharge_date + 30
             AND a.discharge_disposition <> 'planned_readmission' AS refined_readmitted
    FROM all_encounters a
    CROSS JOIN extract_end x
    LEFT JOIN inpatient_stays i ON i.encounter_id = a.encounter_id
)
SELECT s.specialty_name,
       count(*) FILTER (WHERE c.literal_index)                          AS literal_discharges,
       count(*) FILTER (WHERE c.literal_index AND c.literal_readmitted) AS literal_readmissions,
       round(100.0 * count(*) FILTER (WHERE c.literal_index AND c.literal_readmitted)
             / nullif(count(*) FILTER (WHERE c.literal_index), 0), 1)   AS literal_rate_pct,
       count(*) FILTER (WHERE c.refined_index)                          AS refined_discharges,
       count(*) FILTER (WHERE c.refined_index AND c.refined_readmitted) AS refined_readmissions,
       round(100.0 * count(*) FILTER (WHERE c.refined_index AND c.refined_readmitted)
             / nullif(count(*) FILTER (WHERE c.refined_index), 0), 1)   AS refined_rate_pct
FROM classified c
JOIN clinical.specialties s ON s.specialty_id = c.specialty_id
GROUP BY s.specialty_name
ORDER BY refined_rate_pct DESC, s.specialty_name;
