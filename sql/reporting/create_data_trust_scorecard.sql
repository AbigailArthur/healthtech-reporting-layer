-- Create the data-quality results table and the v_data_trust_scorecard view.
-- Safe to re-run; keeps existing results. See docs/improvement.md.

\set QUIET on
\set ON_ERROR_STOP on
\pset pager off

BEGIN;
SET LOCAL ROLE reporting_refresh;
SET LOCAL search_path TO reporting;

CREATE TABLE IF NOT EXISTS data_quality_result (
    refresh_id  bigint  NOT NULL REFERENCES refresh_log,
    check_code  text    NOT NULL,
    check_name  text    NOT NULL,
    measured    numeric NOT NULL,
    status      text    NOT NULL CHECK (status IN ('PASS', 'WARN', 'FAIL', 'INFO')),
    PRIMARY KEY (refresh_id, check_code)
);

CREATE OR REPLACE VIEW v_data_trust_scorecard AS
WITH ordered_refreshes AS (
    SELECT refresh_id, finished_at,
           row_number() OVER (ORDER BY refresh_id DESC) AS recency
    FROM refresh_log
),
latest AS (SELECT refresh_id, finished_at FROM ordered_refreshes WHERE recency = 1),
previous AS (SELECT refresh_id FROM ordered_refreshes WHERE recency = 2)
SELECT 'DQ00'::text AS check_code,
       'Hours since last successful refresh'::text AS check_name,
       round((extract(epoch FROM now() - l.finished_at) / 3600)::numeric, 1) AS measured,
       NULL::numeric AS previous,
       NULL::numeric AS change,
       CASE WHEN now() - l.finished_at > interval '26 hours' THEN 'WARN' ELSE 'PASS' END AS status
FROM latest l
UNION ALL
SELECT c.check_code, c.check_name, c.measured, p.measured, c.measured - p.measured, c.status
FROM data_quality_result c
JOIN latest l ON l.refresh_id = c.refresh_id
LEFT JOIN previous pr ON true
LEFT JOIN data_quality_result p ON p.refresh_id = pr.refresh_id AND p.check_code = c.check_code;

COMMIT;

\echo 'Data trust scorecard objects created.'
