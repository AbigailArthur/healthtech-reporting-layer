WITH encounter_diagnoses AS (
    SELECT DISTINCT encounter_id, replace(icd10_code, '.', '') AS icd10_code
    FROM clinical.diagnoses
),
encounter_procedures AS (
    SELECT DISTINCT encounter_id, cpt_code
    FROM clinical.procedures
)
SELECT d.icd10_code,
       p.cpt_code,
       count(*) AS encounters
FROM encounter_diagnoses d
JOIN encounter_procedures p ON p.encounter_id = d.encounter_id
GROUP BY d.icd10_code, p.cpt_code
ORDER BY encounters DESC, d.icd10_code, p.cpt_code
LIMIT 20;
