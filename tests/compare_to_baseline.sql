\set QUIET on
\set ON_ERROR_STOP on
\pset pager off
SET client_min_messages = warning;

CREATE TEMPORARY TABLE comparison (
    question        text,
    baseline_rows   bigint,
    reporting_rows  bigint,
    mismatched_rows bigint
);

\set question q1_specialty_volume
\ir compare_question.sql
\set question q2_diagnosis_procedure_pairs
\ir compare_question.sql
\set question q3_readmission_rate
\ir compare_question.sql
\set question q4_revenue_by_specialty
\ir compare_question.sql

SELECT question, baseline_rows, reporting_rows, mismatched_rows,
       CASE WHEN mismatched_rows = 0 AND baseline_rows = reporting_rows THEN 'PASS' ELSE 'FAIL' END AS result
FROM comparison
ORDER BY question;
