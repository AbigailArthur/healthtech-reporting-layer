-- Load the supplied clinical extract into the clinical schema, all or nothing:
-- the schema rebuild and all eight COPY commands run in one transaction.
-- Run: psql -v confirm_reload=1 -f sql/clinical/load_clinical.sql  (optional: -v data_dir=<folder>)

\set ON_ERROR_STOP on
\pset pager off

\if :{?confirm_reload}
\else
    \echo 'Refusing to run: this drops and rebuilds the clinical schema.'
    \echo 'Re-run with -v confirm_reload=1 if that is what you want.'
    DO $$ BEGIN RAISE EXCEPTION 'confirm_reload not set; nothing was changed'; END $$;
\endif

\if :{?data_dir}
\else
    \set data_dir /workspace/data/raw
\endif
\echo 'Loading clinical extract from' :data_dir

\set specialties_csv :data_dir '/specialties.csv'
\set departments_csv :data_dir '/departments.csv'
\set providers_csv   :data_dir '/providers.csv'
\set patients_csv    :data_dir '/patients.csv'
\set encounters_csv  :data_dir '/encounters.csv'
\set diagnoses_csv   :data_dir '/diagnoses.csv'
\set procedures_csv  :data_dir '/procedures.csv'
\set billing_csv     :data_dir '/billing.csv'

\timing on

BEGIN;
\ir schema.sql

-- NULL '' matches the supplied load.sql: an empty CSV field becomes NULL.
COPY specialties (specialty_id, specialty_name)
    FROM :'specialties_csv' WITH (FORMAT csv, HEADER true, NULL '');
COPY departments (department_id, department_name, hospital_id, hospital_name)
    FROM :'departments_csv' WITH (FORMAT csv, HEADER true, NULL '');
COPY providers (provider_id, full_name, specialty_id, department_id, npi, active, hired_at)
    FROM :'providers_csv' WITH (FORMAT csv, HEADER true, NULL '');
COPY patients (patient_id, first_name, last_name, date_of_birth, sex, city, region, registered_at)
    FROM :'patients_csv' WITH (FORMAT csv, HEADER true, NULL '');
COPY encounters (encounter_id, patient_id, provider_id, department_id, visit_type,
                 admission_date, discharge_date, admission_source,
                 discharge_disposition, specialty_id)
    FROM :'encounters_csv' WITH (FORMAT csv, HEADER true, NULL '');
COPY diagnoses (diagnosis_id, encounter_id, icd10_code, icd10_description, is_primary, diagnosed_at)
    FROM :'diagnoses_csv' WITH (FORMAT csv, HEADER true, NULL '');
COPY procedures (procedure_id, encounter_id, cpt_code, cpt_description, performed_at, provider_id)
    FROM :'procedures_csv' WITH (FORMAT csv, HEADER true, NULL '');
COPY billing (billing_id, encounter_id, charge_amount, payer_type, billed_at, paid_amount, payment_status)
    FROM :'billing_csv' WITH (FORMAT csv, HEADER true, NULL '');

-- Refuse to commit if any table came out empty (e.g. a header-only file).
DO $$
DECLARE
    table_name text;
    has_rows   boolean;
BEGIN
    FOREACH table_name IN ARRAY ARRAY['specialties', 'departments', 'providers', 'patients',
                                      'encounters', 'diagnoses', 'procedures', 'billing']
    LOOP
        EXECUTE format('SELECT EXISTS (SELECT 1 FROM clinical.%I)', table_name) INTO has_rows;
        IF NOT has_rows THEN
            RAISE EXCEPTION 'clinical.% is empty; rolling back the load', table_name;
        END IF;
    END LOOP;
END $$;

COMMIT;

-- Planner statistics, so later timings reflect a normally maintained database.
ANALYZE clinical.specialties, clinical.departments, clinical.providers, clinical.patients,
        clinical.encounters, clinical.diagnoses, clinical.procedures, clinical.billing;

\timing off

SELECT 'specialties' AS table_name, count(*) AS row_count FROM clinical.specialties
UNION ALL SELECT 'departments', count(*) FROM clinical.departments
UNION ALL SELECT 'providers',   count(*) FROM clinical.providers
UNION ALL SELECT 'patients',    count(*) FROM clinical.patients
UNION ALL SELECT 'encounters',  count(*) FROM clinical.encounters
UNION ALL SELECT 'diagnoses',   count(*) FROM clinical.diagnoses
UNION ALL SELECT 'procedures',  count(*) FROM clinical.procedures
UNION ALL SELECT 'billing',     count(*) FROM clinical.billing
ORDER BY table_name;
