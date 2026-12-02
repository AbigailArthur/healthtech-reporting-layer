SELECT s.specialty_name,
       e.visit_type,
       date_trunc('month', e.admission_date)::date AS month,
       count(*)                                    AS encounters,
       count(DISTINCT e.patient_id)                AS distinct_patients
FROM clinical.encounters e
JOIN clinical.specialties s ON s.specialty_id = e.specialty_id
GROUP BY s.specialty_name, e.visit_type, date_trunc('month', e.admission_date)
ORDER BY s.specialty_name, e.visit_type, month;
