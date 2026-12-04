-- Copy patients and their encounters, diagnoses, procedures and bills N times under
-- new IDs, to time queries at larger volumes. Re-runnable; factor 1 restores the extract.
-- Run: psql -v factor=4 -f sql/clinical/scale_clinical.sql

\set QUIET on
\set ON_ERROR_STOP on
\pset pager off

\if :{?factor}
\else
    \echo 'Usage: -v factor=N  (1 = supplied extract only, 4 = default scale, 12 = 3x scale)'
    DO $$ BEGIN RAISE EXCEPTION 'factor not set; nothing was changed'; END $$;
\endif

SELECT :'factor' ~ '^([1-9][0-9]?|100)$' AS factor_is_valid \gset
\if :factor_is_valid
\else
    DO $$ BEGIN RAISE EXCEPTION 'factor must be a whole number from 1 to 100'; END $$;
\endif

\echo 'Scaling clinical extract to factor' :factor
\timing on

BEGIN;

DELETE FROM clinical.billing    WHERE billing_id   >= 10000000;
DELETE FROM clinical.procedures WHERE procedure_id >= 10000000;
DELETE FROM clinical.diagnoses  WHERE diagnosis_id >= 10000000;
DELETE FROM clinical.encounters WHERE encounter_id >= 10000000;
DELETE FROM clinical.patients   WHERE patient_id   >= 10000000;

CREATE TEMPORARY TABLE copy_offsets ON COMMIT DROP AS
SELECT copy_number * 10000000 AS id_offset
FROM generate_series(1, :'factor'::int - 1) AS copy_number;

INSERT INTO clinical.patients
SELECT p.patient_id + o.id_offset, p.first_name, p.last_name, p.date_of_birth, p.sex,
       p.city, p.region, p.registered_at
FROM clinical.patients p CROSS JOIN copy_offsets o;

INSERT INTO clinical.encounters
SELECT e.encounter_id + o.id_offset, e.patient_id + o.id_offset, e.provider_id, e.department_id,
       e.visit_type, e.admission_date, e.discharge_date, e.admission_source,
       e.discharge_disposition, e.specialty_id
FROM clinical.encounters e CROSS JOIN copy_offsets o;

INSERT INTO clinical.diagnoses
SELECT d.diagnosis_id + o.id_offset, d.encounter_id + o.id_offset, d.icd10_code,
       d.icd10_description, d.is_primary, d.diagnosed_at
FROM clinical.diagnoses d CROSS JOIN copy_offsets o;

INSERT INTO clinical.procedures
SELECT pr.procedure_id + o.id_offset, pr.encounter_id + o.id_offset, pr.cpt_code,
       pr.cpt_description, pr.performed_at, pr.provider_id
FROM clinical.procedures pr CROSS JOIN copy_offsets o;

INSERT INTO clinical.billing
SELECT b.billing_id + o.id_offset, b.encounter_id + o.id_offset, b.charge_amount, b.payer_type,
       b.billed_at, b.paid_amount, b.payment_status
FROM clinical.billing b CROSS JOIN copy_offsets o;

COMMIT;

VACUUM (ANALYZE) clinical.patients, clinical.encounters, clinical.diagnoses,
                 clinical.procedures, clinical.billing;

\timing off

SELECT 'patients' AS table_name, count(*) AS row_count FROM clinical.patients
UNION ALL SELECT 'encounters', count(*) FROM clinical.encounters
UNION ALL SELECT 'diagnoses',  count(*) FROM clinical.diagnoses
UNION ALL SELECT 'procedures', count(*) FROM clinical.procedures
UNION ALL SELECT 'billing',    count(*) FROM clinical.billing
ORDER BY table_name;
