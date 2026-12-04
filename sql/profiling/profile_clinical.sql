-- Data-quality checks P01-P20 on the clinical schema; prints counts only, no patient data.
-- Run at factor 1. Output: docs/evidence/profiling_results.txt; findings: docs/findings.md.

\set QUIET on
\set ON_ERROR_STOP on
\pset pager off
SET search_path TO clinical;

\echo '=== P01 Orphan references (no matching parent row; no foreign keys exist) ==='
SELECT 'encounters.patient_id -> patients' AS reference, count(*) AS orphan_rows
FROM encounters e WHERE NOT EXISTS (SELECT 1 FROM patients p WHERE p.patient_id = e.patient_id)
UNION ALL
SELECT 'encounters.provider_id -> providers', count(*)
FROM encounters e WHERE NOT EXISTS (SELECT 1 FROM providers p WHERE p.provider_id = e.provider_id)
UNION ALL
SELECT 'billing.encounter_id -> encounters', count(*)
FROM billing b WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = b.encounter_id)
UNION ALL
SELECT 'diagnoses.encounter_id -> encounters', count(*)
FROM diagnoses d WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = d.encounter_id)
UNION ALL
SELECT 'procedures.encounter_id -> encounters', count(*)
FROM procedures pr WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = pr.encounter_id)
UNION ALL
SELECT 'encounters.department_id -> departments', count(*)
FROM encounters e
WHERE e.department_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM departments d WHERE d.department_id = e.department_id)
UNION ALL
SELECT 'encounters.specialty_id -> specialties', count(*)
FROM encounters e WHERE NOT EXISTS (SELECT 1 FROM specialties s WHERE s.specialty_id = e.specialty_id)
ORDER BY reference;

\echo '=== P02 Encounters with no diagnosis and no bill ==='
WITH diagnosed AS (SELECT DISTINCT encounter_id FROM diagnoses),
     billed    AS (SELECT DISTINCT encounter_id FROM billing)
SELECT count(*) FILTER (WHERE d.encounter_id IS NULL)                            AS no_diagnosis,
       count(*) FILTER (WHERE b.encounter_id IS NULL)                            AS no_bill,
       count(*) FILTER (WHERE d.encounter_id IS NULL AND b.encounter_id IS NULL) AS neither
FROM encounters e
LEFT JOIN diagnosed d ON d.encounter_id = e.encounter_id
LEFT JOIN billed    b ON b.encounter_id = e.encounter_id;

\echo '=== P03 Billing rows per encounter, and exact duplicates (same encounter, amount, date) ==='
WITH per_encounter AS (
    SELECT encounter_id, count(*) AS bill_rows,
           count(DISTINCT (charge_amount, billed_at)) AS distinct_bills
    FROM billing GROUP BY encounter_id
)
SELECT bill_rows, count(*) AS encounters,
       count(*) FILTER (WHERE distinct_bills < bill_rows) AS with_exact_duplicate
FROM per_encounter GROUP BY bill_rows ORDER BY bill_rows;

\echo '=== P04 Charge amounts: negatives, overpayments, range by visit type ==='
SELECT e.visit_type,
       count(*)                                          AS bills,
       count(*) FILTER (WHERE b.charge_amount < 0)       AS negative_charge,
       count(*) FILTER (WHERE b.paid_amount > b.charge_amount AND b.charge_amount >= 0) AS paid_more_than_charged,
       min(b.charge_amount)                              AS min_charge,
       percentile_disc(0.5) WITHIN GROUP (ORDER BY b.charge_amount) AS median_charge,
       max(b.charge_amount)                              AS max_charge
FROM billing b
JOIN encounters e ON e.encounter_id = b.encounter_id
GROUP BY e.visit_type ORDER BY e.visit_type;

\echo '=== P05 Payment status versus paid amount ==='
SELECT payment_status, count(*) AS bills,
       count(*) FILTER (WHERE paid_amount = 0)              AS paid_zero,
       count(*) FILTER (WHERE paid_amount = charge_amount)  AS paid_in_full,
       count(*) FILTER (WHERE paid_amount > 0 AND paid_amount < charge_amount) AS paid_partly
FROM billing GROUP BY payment_status ORDER BY payment_status;

\echo '=== P06 encounters.department_id missing, by period ==='
SELECT CASE WHEN department_id IS NULL THEN 'missing' ELSE 'present' END AS department_id,
       count(*) AS encounters, min(admission_date) AS first_admission, max(admission_date) AS last_admission
FROM encounters GROUP BY 1 ORDER BY 1;

\echo '=== P07 Encounter dates: open encounters and discharge before admission ==='
SELECT visit_type, count(*) AS encounters,
       count(*) FILTER (WHERE discharge_date IS NULL)           AS never_discharged,
       count(*) FILTER (WHERE discharge_date < admission_date)  AS discharged_before_admitted,
       count(*) FILTER (WHERE discharge_date > admission_date)  AS multi_day
FROM encounters GROUP BY visit_type ORDER BY visit_type;

\echo '=== P08 Specialty disagreements on the same encounter ==='
SELECT count(*) AS encounters_checked,
       count(*) FILTER (WHERE e.specialty_id <> p.specialty_id) AS encounter_vs_provider_specialty,
       count(*) FILTER (WHERE d.department_name <> s.specialty_name) AS encounter_vs_department_specialty
FROM encounters e
JOIN providers p        ON p.provider_id = e.provider_id
JOIN specialties s      ON s.specialty_id = e.specialty_id
LEFT JOIN departments d ON d.department_id = e.department_id;

\echo '=== P09 Procedures performed by a provider other than the encounter provider ==='
SELECT count(*) AS procedures,
       count(*) FILTER (WHERE pr.provider_id <> e.provider_id) AS different_provider
FROM procedures pr
JOIN encounters e ON e.encounter_id = pr.encounter_id;

\echo '=== P10 Diagnoses and procedures dated outside their encounter ==='
SELECT 'diagnoses' AS source,
       count(*) FILTER (WHERE d.diagnosed_at < e.admission_date) AS before_admission,
       count(*) FILTER (WHERE d.diagnosed_at > e.discharge_date) AS after_discharge
FROM diagnoses d JOIN encounters e ON e.encounter_id = d.encounter_id
UNION ALL
SELECT 'procedures',
       count(*) FILTER (WHERE pr.performed_at < e.admission_date),
       count(*) FILTER (WHERE pr.performed_at > e.discharge_date)
FROM procedures pr JOIN encounters e ON e.encounter_id = pr.encounter_id
ORDER BY source;

\echo '=== P11 ICD-10 code formatting (with and without the dot) ==='
SELECT count(*) FILTER (WHERE icd10_code LIKE '%.%')      AS rows_with_dot,
       count(*) FILTER (WHERE icd10_code NOT LIKE '%.%' AND length(icd10_code) > 3) AS rows_without_dot,
       count(DISTINCT icd10_code)                         AS distinct_codes_as_stored,
       count(DISTINCT replace(icd10_code, '.', ''))       AS distinct_codes_normalised
FROM diagnoses;

\echo '=== P12 Primary diagnoses per encounter, and repeated codes within an encounter ==='
WITH per_encounter AS (
    SELECT e.encounter_id, count(d.diagnosis_id) FILTER (WHERE d.is_primary) AS primaries
    FROM encounters e LEFT JOIN diagnoses d ON d.encounter_id = e.encounter_id
    GROUP BY e.encounter_id
)
SELECT primaries AS primary_diagnoses, count(*) AS encounters
FROM per_encounter GROUP BY primaries ORDER BY primaries;

SELECT count(*) AS encounter_code_pairs_repeated
FROM (
    SELECT encounter_id, replace(icd10_code, '.', '') AS code
    FROM diagnoses GROUP BY 1, 2 HAVING count(*) > 1
) repeated;

\echo '=== P13 Patient sex codes ==='
SELECT coalesce(sex, '(null)') AS sex_as_stored, count(*) AS patients
FROM patients GROUP BY sex ORDER BY count(*) DESC, sex;

\echo '=== P14 Impossible or implausible patient dates (anchored to the last admission in the extract) ==='
WITH extract_end AS (SELECT max(admission_date) AS last_date FROM encounters)
SELECT count(*) FILTER (WHERE p.date_of_birth > x.last_date)                        AS born_after_extract_end,
       count(*) FILTER (WHERE p.date_of_birth > p.registered_at)                    AS born_after_registration,
       count(*) FILTER (WHERE p.date_of_birth < x.last_date - interval '120 years') AS older_than_120
FROM patients p CROSS JOIN extract_end x;

SELECT count(*) AS encounters_before_patient_birth
FROM encounters e JOIN patients p ON p.patient_id = e.patient_id
WHERE e.admission_date < p.date_of_birth;

\echo '=== P15 Probable duplicate patients (same first name, last name and date of birth) ==='
SELECT count(*) AS duplicate_groups, sum(group_size) AS patient_rows,
       count(*) FILTER (WHERE distinct_places = 1) AS groups_also_same_city_and_region
FROM (
    SELECT count(*) AS group_size, count(DISTINCT (city, region)) AS distinct_places
    FROM patients
    GROUP BY lower(first_name), lower(last_name), date_of_birth
    HAVING count(*) > 1
) groups;

SELECT count(DISTINCT first_name) AS first_names, count(DISTINCT last_name) AS last_names,
       count(DISTINCT date_of_birth) AS birth_dates, count(*) AS patients
FROM patients;

\echo '=== P16 Patients discharged as expired who have later encounters ==='
WITH deaths AS (
    SELECT patient_id, min(discharge_date) AS died_on
    FROM encounters WHERE discharge_disposition = 'expired' GROUP BY patient_id
)
SELECT (SELECT count(*) FROM deaths)                AS patients_recorded_expired,
       count(DISTINCT e.patient_id)                 AS with_later_encounters,
       count(*)                                     AS later_encounters
FROM encounters e JOIN deaths d ON d.patient_id = e.patient_id
WHERE e.admission_date > d.died_on;

\echo '=== P17 Provider department history evidence (encounters since department_id was recorded) ==='
SELECT count(*) AS encounters_with_department,
       count(*) FILTER (WHERE e.department_id <> p.department_id) AS differs_from_provider_current_department
FROM encounters e JOIN providers p ON p.provider_id = e.provider_id
WHERE e.department_id IS NOT NULL;

WITH ordered AS (
    SELECT provider_id, department_id,
           lag(department_id) OVER (PARTITION BY provider_id ORDER BY admission_date, encounter_id) AS previous_department
    FROM encounters WHERE department_id IS NOT NULL
),
per_provider AS (
    SELECT provider_id, count(DISTINCT department_id) AS departments,
           count(*) FILTER (WHERE previous_department <> department_id) AS switches
    FROM ordered GROUP BY provider_id
)
SELECT departments,
       CASE WHEN switches = 1 THEN 'one clean move' ELSE 'alternates back and forth' END AS pattern,
       count(*) AS providers
FROM per_provider WHERE departments > 1
GROUP BY 1, 2 ORDER BY 1, 2;

\echo '=== P18 Readmission definition sensitivity (next encounter within 30 days of discharge) ==='
WITH sequenced AS (
    SELECT patient_id, visit_type, admission_date, discharge_date, discharge_disposition,
           lead(admission_date) OVER w AS next_admission,
           lead(visit_type)     OVER w AS next_visit_type
    FROM encounters
    WINDOW w AS (PARTITION BY patient_id ORDER BY admission_date, encounter_id)
),
flagged AS (
    SELECT *, next_admission BETWEEN discharge_date AND discharge_date + 30 AS within_30
    FROM sequenced
)
SELECT count(*) FILTER (WHERE discharge_date IS NOT NULL)                         AS discharges_any_type,
       count(*) FILTER (WHERE within_30)                                          AS naive_readmissions,
       count(*) FILTER (WHERE within_30 AND next_visit_type = 'outpatient')       AS next_is_outpatient,
       count(*) FILTER (WHERE within_30 AND discharge_disposition = 'planned_readmission') AS planned,
       count(*) FILTER (WHERE within_30 AND discharge_disposition = 'transferred'
                              AND next_admission = discharge_date)                AS same_day_transfer,
       count(*) FILTER (WHERE next_admission < discharge_date)                    AS next_starts_before_discharge,
       count(*) FILTER (WHERE discharge_date IS NULL)                             AS never_discharged,
       count(*) FILTER (WHERE discharge_date > (SELECT max(admission_date) FROM encounters) - 30)
                                                                                  AS discharged_in_last_30_days
FROM flagged;

\echo '=== P19 Department coverage per hospital ==='
SELECT hospital_id, hospital_name, count(*) AS departments
FROM departments GROUP BY hospital_id, hospital_name ORDER BY hospital_id;

SELECT s.specialty_name AS specialty_without_department_at_hospital_3
FROM specialties s
WHERE NOT EXISTS (
    SELECT 1 FROM departments d WHERE d.hospital_id = 3 AND d.department_name = s.specialty_name
)
ORDER BY 1;

\echo '=== P20 Patient age and sex against specialty ==='
SELECT s.specialty_name, count(*) AS encounters,
       count(*) FILTER (WHERE e.admission_date >= p.date_of_birth + interval '18 years') AS adult_patients,
       count(*) FILTER (WHERE upper(p.sex) IN ('M', 'MALE')) AS male_coded_patients
FROM encounters e
JOIN patients p    ON p.patient_id = e.patient_id
JOIN specialties s ON s.specialty_id = e.specialty_id
WHERE s.specialty_name IN ('Paediatrics', 'Obstetrics and Gynaecology')
GROUP BY s.specialty_name ORDER BY s.specialty_name;
