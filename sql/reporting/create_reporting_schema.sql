-- Create the reporting schema (dimensions, facts, bridges, summaries, views, history).
-- Drops the schema and its provider history first; back up the history (README).
-- Run: psql -v confirm_rebuild=1 -f sql/reporting/create_reporting_schema.sql

\set QUIET on
\set ON_ERROR_STOP on
\pset pager off

\if :{?confirm_rebuild}
\else
    \echo 'Refusing to run: this drops the reporting schema, including provider department history.'
    \echo 'Re-run with -v confirm_rebuild=1 if that is what you want.'
    DO $$ BEGIN RAISE EXCEPTION 'confirm_rebuild not set; nothing was changed'; END $$;
\endif

BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'reporting_refresh') THEN
        CREATE ROLE reporting_refresh NOLOGIN;
    END IF;
END $$;

DROP SCHEMA IF EXISTS reporting CASCADE;
CREATE SCHEMA reporting AUTHORIZATION reporting_refresh;

SET ROLE reporting_refresh;
SET search_path TO reporting;

CREATE TABLE dim_specialty (
    specialty_id    integer PRIMARY KEY,
    specialty_name  text NOT NULL UNIQUE
);

CREATE TABLE dim_department (
    department_id    integer PRIMARY KEY,
    department_name  text NOT NULL,
    hospital_id      integer NOT NULL,
    hospital_name    text NOT NULL
);

CREATE TABLE dim_diagnosis_code (
    icd10_code         text PRIMARY KEY CHECK (icd10_code !~ '\.'),
    icd10_description  text NOT NULL
);

CREATE TABLE dim_procedure_code (
    cpt_code         text PRIMARY KEY,
    cpt_description  text NOT NULL
);

CREATE TABLE provider_department_history (
    provider_id    integer NOT NULL,
    department_id  integer NOT NULL REFERENCES dim_department,
    valid_from     date    NOT NULL,
    valid_to       date,
    recorded_at    timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (provider_id, valid_from),
    CHECK (valid_to IS NULL OR valid_to >= valid_from)
);
CREATE UNIQUE INDEX provider_department_history_one_current
    ON provider_department_history (provider_id) WHERE valid_to IS NULL;

CREATE TABLE fact_encounter (
    encounter_id               integer PRIMARY KEY,
    patient_id                 integer NOT NULL,
    provider_id                integer NOT NULL,
    specialty_id               integer NOT NULL REFERENCES dim_specialty,
    department_id              integer REFERENCES dim_department,
    department_source          text    NOT NULL
        CHECK (department_source IN ('recorded', 'inferred_single_department', 'unknown')),
    visit_type                 text    NOT NULL CHECK (visit_type IN ('outpatient', 'inpatient', 'emergency')),
    admission_date             date    NOT NULL,
    admission_month            date    NOT NULL,
    discharge_date             date,
    discharge_disposition      text    NOT NULL,
    patient_missing            boolean NOT NULL,
    provider_missing           boolean NOT NULL,
    discharge_before_admission boolean NOT NULL,
    literal_index              boolean NOT NULL,
    literal_readmitted         boolean NOT NULL,
    refined_index              boolean NOT NULL,
    refined_readmitted         boolean NOT NULL
);

CREATE TABLE fact_bill (
    billing_id       integer PRIMARY KEY,
    encounter_id     integer NOT NULL REFERENCES fact_encounter,
    specialty_id     integer NOT NULL REFERENCES dim_specialty,
    billed_at        date    NOT NULL,
    billed_month     date    NOT NULL,
    charge_amount    numeric(12,2) NOT NULL,
    paid_amount      numeric(12,2) NOT NULL,
    payer_type       text    NOT NULL,
    payment_status   text    NOT NULL
);

CREATE TABLE bridge_encounter_diagnosis (
    encounter_id  integer NOT NULL REFERENCES fact_encounter,
    icd10_code    text    NOT NULL REFERENCES dim_diagnosis_code,
    PRIMARY KEY (encounter_id, icd10_code)
);

CREATE TABLE bridge_encounter_procedure (
    encounter_id  integer NOT NULL REFERENCES fact_encounter,
    cpt_code      text    NOT NULL REFERENCES dim_procedure_code,
    PRIMARY KEY (encounter_id, cpt_code)
);

CREATE TABLE agg_specialty_month_volume (
    specialty_id       integer NOT NULL REFERENCES dim_specialty,
    visit_type         text    NOT NULL,
    month              date    NOT NULL,
    encounters         integer NOT NULL,
    distinct_patients  integer NOT NULL,
    PRIMARY KEY (specialty_id, visit_type, month)
);

CREATE TABLE agg_diagnosis_procedure_pair (
    icd10_code  text    NOT NULL REFERENCES dim_diagnosis_code,
    cpt_code    text    NOT NULL REFERENCES dim_procedure_code,
    encounters  integer NOT NULL,
    PRIMARY KEY (icd10_code, cpt_code)
);

CREATE TABLE agg_readmission_specialty_month (
    specialty_id          integer NOT NULL REFERENCES dim_specialty,
    discharge_month       date    NOT NULL,
    literal_discharges    integer NOT NULL,
    literal_readmissions  integer NOT NULL,
    refined_discharges    integer NOT NULL,
    refined_readmissions  integer NOT NULL,
    PRIMARY KEY (specialty_id, discharge_month)
);

CREATE TABLE agg_revenue_specialty_month (
    specialty_id   integer NOT NULL REFERENCES dim_specialty,
    month          date    NOT NULL,
    billed_amount  numeric(14,2) NOT NULL,
    paid_amount    numeric(14,2) NOT NULL,
    PRIMARY KEY (specialty_id, month)
);

CREATE TABLE refresh_log (
    refresh_id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    started_at           timestamptz NOT NULL,
    finished_at          timestamptz NOT NULL,
    source_encounters    integer NOT NULL,
    fact_encounters      integer NOT NULL,
    fact_bills           integer NOT NULL,
    duplicate_bills_removed integer NOT NULL,
    orphan_bills_excluded   integer NOT NULL,
    provider_moves_recorded integer NOT NULL
);

CREATE VIEW v_specialty_month_volume AS
SELECT s.specialty_name, a.visit_type, a.month, a.encounters, a.distinct_patients
FROM agg_specialty_month_volume a
JOIN dim_specialty s ON s.specialty_id = a.specialty_id;

CREATE VIEW v_diagnosis_procedure_pairs AS
SELECT a.icd10_code, d.icd10_description, a.cpt_code, p.cpt_description, a.encounters
FROM agg_diagnosis_procedure_pair a
JOIN dim_diagnosis_code d ON d.icd10_code = a.icd10_code
JOIN dim_procedure_code p ON p.cpt_code = a.cpt_code;

CREATE VIEW v_readmission_rate AS
SELECT s.specialty_name,
       sum(a.literal_discharges)::integer   AS literal_discharges,
       sum(a.literal_readmissions)::integer AS literal_readmissions,
       round(100.0 * sum(a.literal_readmissions) / nullif(sum(a.literal_discharges), 0), 1) AS literal_rate_pct,
       sum(a.refined_discharges)::integer   AS refined_discharges,
       sum(a.refined_readmissions)::integer AS refined_readmissions,
       round(100.0 * sum(a.refined_readmissions) / nullif(sum(a.refined_discharges), 0), 1) AS refined_rate_pct
FROM agg_readmission_specialty_month a
JOIN dim_specialty s ON s.specialty_id = a.specialty_id
GROUP BY s.specialty_name;

CREATE VIEW v_revenue_specialty_month AS
SELECT s.specialty_name, a.month, a.billed_amount, a.paid_amount
FROM agg_revenue_specialty_month a
JOIN dim_specialty s ON s.specialty_id = a.specialty_id;

RESET ROLE;
COMMIT;

\echo 'Reporting schema created.'
