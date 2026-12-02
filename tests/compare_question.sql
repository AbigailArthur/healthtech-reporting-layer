\set baseline_sql `sed 's/;[[:space:]]*$//' sql/baseline/:question.sql`
\set reporting_sql `sed 's/;[[:space:]]*$//' sql/reporting/:question.sql`

DROP TABLE IF EXISTS baseline_result, reporting_result;
CREATE TEMPORARY TABLE baseline_result AS :baseline_sql;
CREATE TEMPORARY TABLE reporting_result AS :reporting_sql;

INSERT INTO comparison
SELECT :'question',
       (SELECT count(*) FROM baseline_result),
       (SELECT count(*) FROM reporting_result),
       (SELECT count(*) FROM (SELECT * FROM baseline_result EXCEPT ALL SELECT * FROM reporting_result) b)
     + (SELECT count(*) FROM (SELECT * FROM reporting_result EXCEPT ALL SELECT * FROM baseline_result) r);
