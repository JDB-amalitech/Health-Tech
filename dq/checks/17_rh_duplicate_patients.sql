-- DQ 17  Readmission hole: duplicate patient records hide readmissions.
-- Index stays whose 30-day inpatient readmission is recorded under a DIFFERENT
-- patient_id of the same person (dq.person), so a join on patient_id cannot
-- see it.
SELECT 'index stays with a 30-day inpatient readmission visible only via a duplicate patient_id' AS check_item,
       count(DISTINCT i.encounter_id) AS affected_rows,
       (SELECT count(*) FROM dq.index_stay) AS base_rows
FROM dq.index_stay i
JOIN dq.person a ON a.patient_id = i.patient_id AND a.records > 1
JOIN dq.person b ON b.person_key = a.person_key AND b.patient_id <> a.patient_id
JOIN clinical.encounters r
  ON r.patient_id      = b.patient_id
 AND r.visit_type      = 'inpatient'
 AND r.admission_date >= i.discharge_date
 AND r.admission_date <= i.discharge_date + 30;
