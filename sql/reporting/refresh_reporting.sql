\set QUIET on
\set ON_ERROR_STOP on
\pset pager off

\if :{?as_of}
\else
    SELECT current_date AS as_of \gset
\endif
SELECT clock_timestamp() AS refresh_started \gset
\echo 'Refreshing reporting layer; provider department snapshot as of' :as_of

GRANT USAGE ON SCHEMA clinical TO reporting_refresh;
GRANT SELECT ON ALL TABLES IN SCHEMA clinical TO reporting_refresh;

\timing on

BEGIN;
SET LOCAL ROLE reporting_refresh;
SET LOCAL search_path TO reporting;

INSERT INTO dim_specialty (specialty_id, specialty_name)
SELECT specialty_id, specialty_name FROM clinical.specialties
ON CONFLICT (specialty_id) DO UPDATE SET specialty_name = EXCLUDED.specialty_name;

INSERT INTO dim_department (department_id, department_name, hospital_id, hospital_name)
SELECT department_id, department_name, hospital_id, hospital_name FROM clinical.departments
ON CONFLICT (department_id) DO UPDATE
SET department_name = EXCLUDED.department_name,
    hospital_id     = EXCLUDED.hospital_id,
    hospital_name   = EXCLUDED.hospital_name;

INSERT INTO dim_diagnosis_code (icd10_code, icd10_description)
SELECT DISTINCT ON (replace(icd10_code, '.', '')) replace(icd10_code, '.', ''), icd10_description
FROM clinical.diagnoses
ORDER BY replace(icd10_code, '.', ''), icd10_description
ON CONFLICT (icd10_code) DO UPDATE SET icd10_description = EXCLUDED.icd10_description;

INSERT INTO dim_procedure_code (cpt_code, cpt_description)
SELECT DISTINCT ON (cpt_code) cpt_code, cpt_description
FROM clinical.procedures
ORDER BY cpt_code, cpt_description
ON CONFLICT (cpt_code) DO UPDATE SET cpt_description = EXCLUDED.cpt_description;

UPDATE provider_department_history h
SET department_id = p.department_id
FROM clinical.providers p
WHERE h.provider_id = p.provider_id
  AND h.valid_to IS NULL
  AND h.valid_from = :'as_of'::date
  AND h.department_id <> p.department_id;

WITH closed AS (
    UPDATE provider_department_history h
    SET valid_to = :'as_of'::date - 1
    FROM clinical.providers p
    WHERE h.provider_id = p.provider_id
      AND h.valid_to IS NULL
      AND h.valid_from < :'as_of'::date
      AND h.department_id <> p.department_id
    RETURNING h.provider_id
)
SELECT count(*) AS provider_moves FROM closed \gset

INSERT INTO provider_department_history (provider_id, department_id, valid_from)
SELECT p.provider_id, p.department_id, :'as_of'::date
FROM clinical.providers p
WHERE NOT EXISTS (
    SELECT 1 FROM provider_department_history h
    WHERE h.provider_id = p.provider_id AND h.valid_to IS NULL
);

TRUNCATE agg_specialty_month_volume, agg_diagnosis_procedure_pair,
         agg_readmission_specialty_month, agg_revenue_specialty_month,
         bridge_encounter_diagnosis, bridge_encounter_procedure,
         fact_bill, fact_encounter;

INSERT INTO fact_encounter
WITH extract_end AS (
    SELECT max(admission_date) AS last_date FROM clinical.encounters
),
single_department_providers AS (
    SELECT provider_id, min(department_id) AS department_id
    FROM clinical.encounters
    WHERE department_id IS NOT NULL
    GROUP BY provider_id
    HAVING count(DISTINCT department_id) = 1
),
sequenced AS (
    SELECT e.*,
           lead(e.admission_date) OVER (PARTITION BY e.patient_id
                                        ORDER BY e.admission_date, e.encounter_id) AS next_any_admission
    FROM clinical.encounters e
),
next_inpatient AS (
    SELECT encounter_id,
           lead(admission_date) OVER (PARTITION BY patient_id
                                      ORDER BY admission_date, encounter_id) AS next_inpatient_admission
    FROM clinical.encounters
    WHERE visit_type = 'inpatient'
)
SELECT s.encounter_id,
       s.patient_id,
       s.provider_id,
       s.specialty_id,
       coalesce(s.department_id, sdp.department_id),
       CASE WHEN s.department_id IS NOT NULL THEN 'recorded'
            WHEN sdp.department_id IS NOT NULL THEN 'inferred_single_department'
            ELSE 'unknown' END,
       s.visit_type,
       s.admission_date,
       date_trunc('month', s.admission_date)::date,
       s.discharge_date,
       s.discharge_disposition,
       NOT EXISTS (SELECT 1 FROM clinical.patients p WHERE p.patient_id = s.patient_id),
       NOT EXISTS (SELECT 1 FROM clinical.providers p WHERE p.provider_id = s.provider_id),
       coalesce(s.discharge_date < s.admission_date, false),
       s.discharge_date IS NOT NULL,
       coalesce(s.next_any_admission BETWEEN s.discharge_date AND s.discharge_date + 30, false),
       coalesce(s.visit_type = 'inpatient'
                AND s.discharge_date >= s.admission_date
                AND s.discharge_disposition NOT IN ('expired', 'transferred', 'against_advice')
                AND s.discharge_date <= x.last_date - 30, false),
       coalesce(ni.next_inpatient_admission BETWEEN s.discharge_date AND s.discharge_date + 30
                AND s.discharge_disposition <> 'planned_readmission', false)
FROM sequenced s
CROSS JOIN extract_end x
LEFT JOIN single_department_providers sdp ON sdp.provider_id = s.provider_id
LEFT JOIN next_inpatient ni ON ni.encounter_id = s.encounter_id;

INSERT INTO fact_bill
SELECT DISTINCT ON (b.encounter_id, b.charge_amount, b.billed_at)
       b.billing_id, b.encounter_id, f.specialty_id, b.billed_at,
       date_trunc('month', b.billed_at)::date,
       b.charge_amount, b.paid_amount, b.payer_type, b.payment_status
FROM clinical.billing b
JOIN fact_encounter f ON f.encounter_id = b.encounter_id
ORDER BY b.encounter_id, b.charge_amount, b.billed_at, b.billing_id;

INSERT INTO bridge_encounter_diagnosis (encounter_id, icd10_code)
SELECT DISTINCT d.encounter_id, replace(d.icd10_code, '.', '')
FROM clinical.diagnoses d
WHERE EXISTS (SELECT 1 FROM fact_encounter f WHERE f.encounter_id = d.encounter_id);

INSERT INTO bridge_encounter_procedure (encounter_id, cpt_code)
SELECT DISTINCT pr.encounter_id, pr.cpt_code
FROM clinical.procedures pr
WHERE EXISTS (SELECT 1 FROM fact_encounter f WHERE f.encounter_id = pr.encounter_id);

INSERT INTO agg_specialty_month_volume
SELECT specialty_id, visit_type, admission_month, count(*), count(DISTINCT patient_id)
FROM fact_encounter
GROUP BY specialty_id, visit_type, admission_month;

INSERT INTO agg_diagnosis_procedure_pair
SELECT d.icd10_code, p.cpt_code, count(*)
FROM bridge_encounter_diagnosis d
JOIN bridge_encounter_procedure p ON p.encounter_id = d.encounter_id
GROUP BY d.icd10_code, p.cpt_code;

INSERT INTO agg_readmission_specialty_month
SELECT specialty_id,
       date_trunc('month', discharge_date)::date,
       count(*),
       count(*) FILTER (WHERE literal_readmitted),
       count(*) FILTER (WHERE refined_index),
       count(*) FILTER (WHERE refined_index AND refined_readmitted)
FROM fact_encounter
WHERE literal_index
GROUP BY specialty_id, date_trunc('month', discharge_date);

INSERT INTO agg_revenue_specialty_month
SELECT specialty_id, billed_month, sum(charge_amount), sum(paid_amount)
FROM fact_bill
GROUP BY specialty_id, billed_month;

INSERT INTO refresh_log (started_at, finished_at, source_encounters, fact_encounters, fact_bills,
                         duplicate_bills_removed, orphan_bills_excluded, provider_moves_recorded)
SELECT :'refresh_started'::timestamptz,
       clock_timestamp(),
       (SELECT count(*) FROM clinical.encounters),
       (SELECT count(*) FROM fact_encounter),
       (SELECT count(*) FROM fact_bill),
       (SELECT count(*) FROM clinical.billing b
         WHERE EXISTS (SELECT 1 FROM fact_encounter f WHERE f.encounter_id = b.encounter_id))
         - (SELECT count(*) FROM fact_bill),
       (SELECT count(*) FROM clinical.billing b
         WHERE NOT EXISTS (SELECT 1 FROM fact_encounter f WHERE f.encounter_id = b.encounter_id)),
       :provider_moves;

COMMIT;

ANALYZE reporting.fact_encounter, reporting.fact_bill, reporting.bridge_encounter_diagnosis,
        reporting.bridge_encounter_procedure, reporting.agg_specialty_month_volume,
        reporting.agg_diagnosis_procedure_pair, reporting.agg_readmission_specialty_month,
        reporting.agg_revenue_specialty_month, reporting.provider_department_history;

\timing off

SELECT refresh_id, finished_at - started_at AS duration, source_encounters, fact_encounters,
       fact_bills, duplicate_bills_removed, orphan_bills_excluded, provider_moves_recorded
FROM reporting.refresh_log
ORDER BY refresh_id DESC
LIMIT 1;
