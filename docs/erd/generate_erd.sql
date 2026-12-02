\set QUIET on
\set ON_ERROR_STOP on
\pset pager off
\pset format unaligned
\pset tuples_only on

WITH layout (schema_name, table_name, x, y, fill, stroke) AS (
    VALUES
    ('clinical', 'patients',        40,  40, '#dae8fc', '#6c8ebf'),
    ('clinical', 'encounters',     400,  40, '#dae8fc', '#6c8ebf'),
    ('clinical', 'providers',      760,  40, '#dae8fc', '#6c8ebf'),
    ('clinical', 'specialties',   1120,  40, '#dae8fc', '#6c8ebf'),
    ('clinical', 'departments',   1120, 220, '#dae8fc', '#6c8ebf'),
    ('clinical', 'diagnoses',       40, 420, '#dae8fc', '#6c8ebf'),
    ('clinical', 'procedures',     400, 420, '#dae8fc', '#6c8ebf'),
    ('clinical', 'billing',        760, 420, '#dae8fc', '#6c8ebf'),
    ('reporting', 'dim_specialty',                  760,   40, '#d5e8d4', '#82b366'),
    ('reporting', 'dim_department',                1120,   40, '#d5e8d4', '#82b366'),
    ('reporting', 'provider_department_history',   1120,  260, '#fff2cc', '#d6b656'),
    ('reporting', 'fact_encounter',                 400,   40, '#dae8fc', '#6c8ebf'),
    ('reporting', 'fact_bill',                      760,  260, '#dae8fc', '#6c8ebf'),
    ('reporting', 'bridge_encounter_diagnosis',      40,   40, '#e1d5e7', '#9673a6'),
    ('reporting', 'bridge_encounter_procedure',      40,  220, '#e1d5e7', '#9673a6'),
    ('reporting', 'dim_diagnosis_code',              40,  420, '#d5e8d4', '#82b366'),
    ('reporting', 'dim_procedure_code',              40,  560, '#d5e8d4', '#82b366'),
    ('reporting', 'agg_specialty_month_volume',     400,  560, '#f8cecc', '#b85450'),
    ('reporting', 'agg_diagnosis_procedure_pair',    40,  700, '#f8cecc', '#b85450'),
    ('reporting', 'agg_readmission_specialty_month', 400,  740, '#f8cecc', '#b85450'),
    ('reporting', 'agg_revenue_specialty_month',    760,  520, '#f8cecc', '#b85450'),
    ('reporting', 'refresh_log',                   1120,  480, '#f5f5f5', '#666666'),
    ('reporting', 'data_quality_result',           1120,  760, '#f5f5f5', '#666666')
),
-- The clinical schema has no foreign keys, so its relationships are listed here,
-- with the number of child rows whose parent is missing (profiling check P01).
logical_relationships (parent_table, child_table, label) AS (
    VALUES
    ('patients',    'encounters', '95 orphans'),
    ('providers',   'encounters', '240 orphans'),
    ('specialties', 'encounters', ''),
    ('departments', 'encounters', 'empty before Jul 2025'),
    ('specialties', 'providers',  ''),
    ('departments', 'providers',  'current only'),
    ('encounters',  'diagnoses',  ''),
    ('encounters',  'procedures', ''),
    ('encounters',  'billing',    '311 orphans')
),
key_columns AS (
    SELECT n.nspname AS schema_name, c.relname AS table_name, a.attname AS column_name,
           bool_or(con.contype = 'p') AS is_pk, bool_or(con.contype = 'f') AS is_fk
    FROM pg_constraint con
    JOIN pg_class c ON c.oid = con.conrelid
    JOIN pg_namespace n ON n.oid = c.relnamespace
    JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum = ANY (con.conkey)
    WHERE con.contype IN ('p', 'f')
    GROUP BY 1, 2, 3
),
columns AS (
    SELECT l.schema_name, l.table_name, a.attnum,
           CASE WHEN k.is_pk THEN 'PK ' WHEN k.is_fk THEN 'FK ' ELSE '   ' END
           || a.attname || ' : ' || format_type(a.atttypid, a.atttypmod) AS label,
           row_number() OVER (PARTITION BY l.schema_name, l.table_name ORDER BY a.attnum) AS position
    FROM layout l
    JOIN pg_namespace n ON n.nspname = l.schema_name
    JOIN pg_class c ON c.relnamespace = n.oid AND c.relname = l.table_name AND c.relkind = 'r'
    JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
    LEFT JOIN key_columns k ON k.schema_name = l.schema_name AND k.table_name = l.table_name
                           AND k.column_name = a.attname
),
table_cells AS (
    SELECT l.schema_name,
           format('<mxCell id="%1$s.%2$s" value="%1$s.%2$s" style="swimlane;fontStyle=1;childLayout=stackLayout;horizontal=1;startSize=26;horizontalStack=0;resizeParent=1;resizeLast=0;collapsible=0;marginBottom=0;fillColor=%3$s;strokeColor=%4$s;" vertex="1" parent="1"><mxGeometry x="%5$s" y="%6$s" width="320" height="%7$s" as="geometry"/></mxCell>',
                  l.schema_name, l.table_name, l.fill, l.stroke, l.x, l.y, 26 + 18 * count(col.*))
           || string_agg(
                  format('<mxCell id="%1$s.%2$s.%3$s" value="%4$s" style="text;strokeColor=none;fillColor=none;align=left;verticalAlign=middle;spacingLeft=6;overflow=hidden;rotatable=0;fontFamily=Courier New;fontSize=11;" vertex="1" parent="%1$s.%2$s"><mxGeometry y="%5$s" width="320" height="18" as="geometry"/></mxCell>',
                         l.schema_name, l.table_name, col.position, col.label, 26 + 18 * (col.position - 1)),
                  '' ORDER BY col.position) AS xml
    FROM layout l
    JOIN columns col ON col.schema_name = l.schema_name AND col.table_name = l.table_name
    GROUP BY l.schema_name, l.table_name, l.fill, l.stroke, l.x, l.y
),
edges AS (
    SELECT 'clinical' AS schema_name,
           format('<mxCell id="rel.clinical.%1$s.%2$s" value="%3$s" style="edgeStyle=orthogonalEdgeStyle;rounded=0;html=1;dashed=1;startArrow=ERmandOne;endArrow=ERmany;startFill=0;endFill=0;fontSize=10;" edge="1" parent="1" source="clinical.%1$s" target="clinical.%2$s"><mxGeometry relative="1" as="geometry"/></mxCell>',
                  parent_table, child_table, label) AS xml
    FROM logical_relationships
    UNION ALL
    SELECT 'reporting',
           format('<mxCell id="rel.%1$s" value="" style="edgeStyle=orthogonalEdgeStyle;rounded=0;html=1;startArrow=ERmandOne;endArrow=ERmany;startFill=0;endFill=0;" edge="1" parent="1" source="reporting.%2$s" target="reporting.%3$s"><mxGeometry relative="1" as="geometry"/></mxCell>',
                  con.conname, parent.relname, child.relname)
    FROM pg_constraint con
    JOIN pg_class child ON child.oid = con.conrelid
    JOIN pg_class parent ON parent.oid = con.confrelid
    JOIN pg_namespace n ON n.oid = child.relnamespace
    WHERE con.contype = 'f' AND n.nspname = 'reporting'
),
pages (schema_name, page_order, page_name, note) AS (
    VALUES
    ('clinical', 1, 'Source schema (clinical)',
     'Source schema as supplied. No foreign keys exist: dashed lines are logical relationships, labelled with the problems found by profiling check P01 and P06. Generated from the database by docs/erd/generate_erd.sql.'),
    ('reporting', 2, 'Reporting schema',
     'Reporting layer. Blue: facts (one row per encounter / bill). Purple: bridges for the diagnosis-procedure many-to-many. Green: dimensions. Yellow: provider department history (type 2). Red: pre-computed summaries behind the v_ views. Grey: refresh log and data-quality results. Solid lines are enforced foreign keys. Generated from the database by docs/erd/generate_erd.sql.')
)
SELECT '<mxfile host="generate_erd.sql">'
       || string_agg(
              format('<diagram id="%1$s" name="%2$s"><mxGraphModel grid="1" gridSize="10" guides="1" connect="1" arrows="1" page="1" pageWidth="1500" pageHeight="1100"><root><mxCell id="0"/><mxCell id="1" parent="0"/><mxCell id="note.%1$s" value="%3$s" style="text;html=1;whiteSpace=wrap;align=left;verticalAlign=top;fontSize=12;fillColor=#ffffff;strokeColor=#999999;" vertex="1" parent="1"><mxGeometry x="40" y="%4$s" width="1400" height="50" as="geometry"/></mxCell>%5$s%6$s</root></mxGraphModel></diagram>',
                     p.schema_name, p.page_name, p.note,
                     CASE p.schema_name WHEN 'clinical' THEN 800 ELSE 1000 END,
                     (SELECT string_agg(t.xml, '') FROM table_cells t WHERE t.schema_name = p.schema_name),
                     (SELECT string_agg(e.xml, '') FROM edges e WHERE e.schema_name = p.schema_name)),
              '' ORDER BY p.page_order)
       || '<diagram id="flow" name="Data flow and refresh"><mxGraphModel grid="1" gridSize="10" guides="1" connect="1" arrows="1" page="1" pageWidth="1500" pageHeight="700"><root>'
       || '<mxCell id="0"/>'
       || '<mxCell id="1" parent="0"/>'
       || '<mxCell id="flow.b1" value="Clinical extract&lt;br&gt;8 CSV files" style="rounded=1;whiteSpace=wrap;html=1;fillColor=#f5f5f5;strokeColor=#666666;fontSize=12;" vertex="1" parent="1"><mxGeometry x="40" y="80" width="240" height="60" as="geometry"/></mxCell>'
       || '<mxCell id="flow.b2" value="clinical schema&lt;br&gt;loaded by load_clinical.sql&lt;br&gt;(all or nothing)" style="rounded=1;whiteSpace=wrap;html=1;fillColor=#dae8fc;strokeColor=#6c8ebf;fontSize=12;" vertex="1" parent="1"><mxGeometry x="40" y="240" width="240" height="80" as="geometry"/></mxCell>'
       || '<mxCell id="flow.b3" value="refresh_reporting.sql&lt;br&gt;nightly at 02:00, one transaction&lt;br&gt;runs as reporting_refresh:&lt;br&gt;read-only on clinical" style="rounded=1;whiteSpace=wrap;html=1;fillColor=#fff2cc;strokeColor=#d6b656;fontSize=12;" vertex="1" parent="1"><mxGeometry x="380" y="230" width="280" height="100" as="geometry"/></mxCell>'
       || '<mxCell id="flow.b4" value="reporting schema&lt;br&gt;dimensions, facts, bridges,&lt;br&gt;provider department history" style="rounded=1;whiteSpace=wrap;html=1;fillColor=#d5e8d4;strokeColor=#82b366;fontSize=12;" vertex="1" parent="1"><mxGeometry x="760" y="120" width="280" height="80" as="geometry"/></mxCell>'
       || '<mxCell id="flow.b5" value="13 data-quality checks and safety gate&lt;br&gt;FAIL (or WARN in strict mode):&lt;br&gt;roll back, keep the last good data" style="rounded=1;whiteSpace=wrap;html=1;fillColor=#f8cecc;strokeColor=#b85450;fontSize=12;" vertex="1" parent="1"><mxGeometry x="760" y="320" width="280" height="100" as="geometry"/></mxCell>'
       || '<mxCell id="flow.b6" value="4 summary tables and v_ views&lt;br&gt;leadership questions in milliseconds" style="rounded=1;whiteSpace=wrap;html=1;fillColor=#d5e8d4;strokeColor=#82b366;fontSize=12;" vertex="1" parent="1"><mxGeometry x="1120" y="120" width="280" height="80" as="geometry"/></mxCell>'
       || '<mxCell id="flow.b7" value="refresh_log and v_data_trust_scorecard&lt;br&gt;freshness, reconciliation, trends" style="rounded=1;whiteSpace=wrap;html=1;fillColor=#f5f5f5;strokeColor=#666666;fontSize=12;" vertex="1" parent="1"><mxGeometry x="1120" y="330" width="280" height="80" as="geometry"/></mxCell>'
       || '<mxCell id="flow.b1.b2" value="COPY" style="edgeStyle=orthogonalEdgeStyle;rounded=0;html=1;endArrow=block;fontSize=10;" edge="1" parent="1" source="flow.b1" target="flow.b2"><mxGeometry relative="1" as="geometry"/></mxCell>'
       || '<mxCell id="flow.b2.b3" value="SELECT only" style="edgeStyle=orthogonalEdgeStyle;rounded=0;html=1;endArrow=block;fontSize=10;" edge="1" parent="1" source="flow.b2" target="flow.b3"><mxGeometry relative="1" as="geometry"/></mxCell>'
       || '<mxCell id="flow.b3.b4" value="rebuild" style="edgeStyle=orthogonalEdgeStyle;rounded=0;html=1;endArrow=block;fontSize=10;" edge="1" parent="1" source="flow.b3" target="flow.b4"><mxGeometry relative="1" as="geometry"/></mxCell>'
       || '<mxCell id="flow.b3.b5" value="check" style="edgeStyle=orthogonalEdgeStyle;rounded=0;html=1;endArrow=block;fontSize=10;" edge="1" parent="1" source="flow.b3" target="flow.b5"><mxGeometry relative="1" as="geometry"/></mxCell>'
       || '<mxCell id="flow.b4.b6" value="summarise" style="edgeStyle=orthogonalEdgeStyle;rounded=0;html=1;endArrow=block;fontSize=10;" edge="1" parent="1" source="flow.b4" target="flow.b6"><mxGeometry relative="1" as="geometry"/></mxCell>'
       || '<mxCell id="flow.b5.b7" value="record" style="edgeStyle=orthogonalEdgeStyle;rounded=0;html=1;endArrow=block;fontSize=10;" edge="1" parent="1" source="flow.b5" target="flow.b7"><mxGeometry relative="1" as="geometry"/></mxCell>'
       || '<mxCell id="note.flow" value="Nightly refresh. The clinical schema is only ever read. A refresh either completes and passes its checks, or rolls back and leaves the previous reporting data in place." style="text;html=1;whiteSpace=wrap;align=left;verticalAlign=top;fontSize=12;fillColor=#ffffff;strokeColor=#999999;" vertex="1" parent="1"><mxGeometry x="40" y="480" width="1360" height="50" as="geometry"/></mxCell>'
       || '</root></mxGraphModel></diagram>'
       || '</mxfile>'
FROM pages p;
