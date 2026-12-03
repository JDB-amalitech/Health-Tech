-- DQ 16  Readmission hole: the last 30 days are incomplete. A stay discharged
-- less than 30 days before the end of the extract has not had its full window
-- yet, so its readmission rate is biased low.
WITH x AS (SELECT max(admission_date) AS extract_end FROM clinical.encounters)
SELECT 'index stays discharged within 30 days of the extract end (window not complete)' AS check_item,
       count(*) FILTER (WHERE i.discharge_date > x.extract_end - 30) AS affected_rows,
       count(*) AS base_rows
FROM dq.index_stay i, x;
