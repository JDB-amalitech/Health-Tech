-- DQ 06  Missing discharge dates
-- A NULL discharge can be legitimate (the patient is still admitted), so split
-- by how long ago the admission was, relative to the end of the extract.
-- An inpatient stay open for 60+ days, or an ED visit open for 2+ days, is far
-- more likely a stay that was never closed in the system.
WITH x AS (SELECT max(admission_date) AS extract_end FROM clinical.encounters)

SELECT 'inpatient: discharge_date NULL' AS check_item,
       count(*) FILTER (WHERE discharge_date IS NULL) AS affected_rows, count(*) AS base_rows
FROM clinical.encounters WHERE visit_type = 'inpatient'

UNION ALL
SELECT 'inpatient: NULL discharge, admitted 60+ days before extract end (likely never closed)',
       count(*) FILTER (WHERE discharge_date IS NULL AND admission_date < x.extract_end - 60), count(*)
FROM clinical.encounters, x WHERE visit_type = 'inpatient'

UNION ALL
SELECT 'emergency: discharge_date NULL',
       count(*) FILTER (WHERE discharge_date IS NULL), count(*)
FROM clinical.encounters WHERE visit_type = 'emergency'

UNION ALL
SELECT 'emergency: NULL discharge, admitted 2+ days before extract end (likely never closed)',
       count(*) FILTER (WHERE discharge_date IS NULL AND admission_date < x.extract_end - 2), count(*)
FROM clinical.encounters, x WHERE visit_type = 'emergency'

UNION ALL
SELECT 'outpatient: discharge_date NULL',
       count(*) FILTER (WHERE discharge_date IS NULL), count(*)
FROM clinical.encounters WHERE visit_type = 'outpatient';
