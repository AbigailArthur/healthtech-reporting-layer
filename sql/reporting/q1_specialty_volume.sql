SELECT specialty_name, visit_type, month, encounters, distinct_patients
FROM reporting.v_specialty_month_volume
ORDER BY specialty_name, visit_type, month;
