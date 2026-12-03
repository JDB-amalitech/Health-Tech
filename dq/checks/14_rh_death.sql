-- DQ 14  Readmission hole: patients who died cannot be readmitted, so their
-- stays leave the denominator. Also checks the death flag can be trusted:
-- activity recorded AFTER a patient's 'expired' encounter is impossible.
SELECT 'index stays discharged as expired (leave the denominator)' AS check_item,
       count(*) FILTER (WHERE discharge_disposition = 'expired') AS affected_rows, count(*) AS base_rows
FROM dq.index_stay

UNION ALL
SELECT 'encounters (any type) with disposition expired',
       count(*) FILTER (WHERE discharge_disposition = 'expired'), count(*)
FROM clinical.encounters

UNION ALL
SELECT 'encounters dated AFTER the same patient''s expired encounter',
       count(*), (SELECT count(*) FROM clinical.encounters)
FROM clinical.encounters e
WHERE EXISTS (SELECT 1 FROM clinical.encounters d
              WHERE d.patient_id = e.patient_id
                AND d.discharge_disposition = 'expired'
                AND e.admission_date > coalesce(d.discharge_date, d.admission_date))

UNION ALL
SELECT 'patients with activity after an expired encounter',
       count(DISTINCT d.patient_id),
       (SELECT count(DISTINCT patient_id) FROM clinical.encounters WHERE discharge_disposition = 'expired')
FROM clinical.encounters d
WHERE d.discharge_disposition = 'expired'
  AND EXISTS (SELECT 1 FROM clinical.encounters e
              WHERE e.patient_id = d.patient_id
                AND e.admission_date > coalesce(d.discharge_date, d.admission_date));
