SELECT icd10_code, cpt_code, encounters
FROM reporting.v_diagnosis_procedure_pairs
ORDER BY encounters DESC, icd10_code, cpt_code
LIMIT 20;
