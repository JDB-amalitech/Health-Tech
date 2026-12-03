-- The MongoDB question, answered inside PostgreSQL with JSONB (no new product).
-- Throwaway copy only (run through experiments/run.sh). Built from the
-- reporting layer that the copy inherited from clinical_1x.
--
--   lab.encounter_doc     one encounter, with diagnoses, procedures and billing embedded
--   lab.patient_timeline  one patient, with every encounter document in date order
--
-- Then the same questions are asked of both models, warm (each query run twice,
-- the second \timing is the one to read).
\timing off
DROP SCHEMA IF EXISTS lab CASCADE;
CREATE SCHEMA lab;

CREATE TABLE lab.encounter_doc AS
SELECT f.encounter_key,
       f.patient_key,
       jsonb_build_object(
           'encounter_id', f.encounter_key,
           'visit_type',   vt.visit_type,
           'specialty',    s.specialty_name,
           'department',   d.department_name,
           'admitted',     ad.date,
           'discharged',   dd.date,
           'disposition',  f.discharge_disposition,
           'diagnoses', coalesce((SELECT jsonb_agg(jsonb_build_object('code', dg.icd10_code, 'primary', b.is_primary)
                                                   ORDER BY dg.icd10_code)
                                  FROM reporting.bridge_encounter_diagnosis b
                                  JOIN reporting.dim_diagnosis dg ON dg.diagnosis_key = b.diagnosis_key
                                  WHERE b.encounter_key = f.encounter_key), '[]'),
           'procedures', coalesce((SELECT jsonb_agg(jsonb_build_object('code', pr.cpt_code) ORDER BY pr.cpt_code)
                                   FROM reporting.bridge_encounter_procedure b
                                   JOIN reporting.dim_procedure pr ON pr.procedure_key = b.procedure_key
                                   WHERE b.encounter_key = f.encounter_key), '[]'),
           'billing', jsonb_build_object('payer', f.payer_type, 'charged', f.charge_amount,
                                         'paid', f.paid_amount, 'status', f.payment_status)
       ) AS doc
FROM reporting.fact_encounter f
JOIN reporting.dim_visit_type vt ON vt.visit_type_key = f.visit_type_key
JOIN reporting.dim_specialty  s  ON s.specialty_key   = f.specialty_key
JOIN reporting.dim_department d  ON d.department_key  = f.department_key
JOIN reporting.dim_date       ad ON ad.date_key       = f.admission_date_key
JOIN reporting.dim_date       dd ON dd.date_key       = f.discharge_date_key;
ALTER TABLE lab.encounter_doc ADD PRIMARY KEY (encounter_key);

CREATE TABLE lab.patient_timeline AS
SELECT p.patient_id,
       jsonb_build_object('patient_id', p.patient_id, 'sex', p.sex, 'region', p.region,
                          'encounters', jsonb_agg(e.doc ORDER BY e.doc->>'admitted', e.encounter_key)) AS doc
FROM lab.encounter_doc e
JOIN reporting.dim_patient p ON p.patient_key = e.patient_key
GROUP BY p.patient_id, p.sex, p.region;
ALTER TABLE lab.patient_timeline ADD PRIMARY KEY (patient_id);
CREATE INDEX encounter_doc_gin ON lab.encounter_doc USING gin (doc jsonb_path_ops);
VACUUM ANALYZE lab.encounter_doc;
VACUUM ANALYZE lab.patient_timeline;

\echo '== sizes'
SELECT 'lab.encounter_doc'    AS object, count(*) AS rows, pg_size_pretty(pg_total_relation_size('lab.encounter_doc')) AS size,
       round(avg(pg_column_size(doc))) AS avg_doc_bytes FROM lab.encounter_doc
UNION ALL
SELECT 'lab.patient_timeline', count(*), pg_size_pretty(pg_total_relation_size('lab.patient_timeline')),
       round(avg(pg_column_size(doc))) FROM lab.patient_timeline;

\timing on
\echo '== A. one patient''s full history - DOCUMENT (one key lookup, one row)'
SELECT doc FROM lab.patient_timeline WHERE patient_id = 700002 \g /dev/null
SELECT doc FROM lab.patient_timeline WHERE patient_id = 700002 \g /dev/null

\echo '== A. one patient''s full history - RELATIONAL star (fact + bridges + dims)'
SELECT f.encounter_key, ad.date, dg.icd10_code, pr.cpt_code, f.charge_amount
FROM reporting.dim_patient p
JOIN reporting.fact_encounter f ON f.patient_key = p.patient_key
JOIN reporting.dim_date ad ON ad.date_key = f.admission_date_key
LEFT JOIN reporting.bridge_encounter_diagnosis bd ON bd.encounter_key = f.encounter_key
LEFT JOIN reporting.dim_diagnosis dg ON dg.diagnosis_key = bd.diagnosis_key
LEFT JOIN reporting.bridge_encounter_procedure bp ON bp.encounter_key = f.encounter_key
LEFT JOIN reporting.dim_procedure pr ON pr.procedure_key = bp.procedure_key
WHERE p.patient_id = 700002 \g /dev/null
SELECT f.encounter_key, ad.date, dg.icd10_code, pr.cpt_code, f.charge_amount
FROM reporting.dim_patient p
JOIN reporting.fact_encounter f ON f.patient_key = p.patient_key
JOIN reporting.dim_date ad ON ad.date_key = f.admission_date_key
LEFT JOIN reporting.bridge_encounter_diagnosis bd ON bd.encounter_key = f.encounter_key
LEFT JOIN reporting.dim_diagnosis dg ON dg.diagnosis_key = bd.diagnosis_key
LEFT JOIN reporting.bridge_encounter_procedure bp ON bp.encounter_key = f.encounter_key
LEFT JOIN reporting.dim_procedure pr ON pr.procedure_key = bp.procedure_key
WHERE p.patient_id = 700002 \g /dev/null

\echo '== B. top diagnosis-procedure pairs across ALL patients - DOCUMENT (unnest every doc)'
SELECT dx->>'code' AS icd10, px->>'code' AS cpt, count(*) AS encounters
FROM lab.encounter_doc e,
     jsonb_array_elements(e.doc->'diagnoses')  dx,
     jsonb_array_elements(e.doc->'procedures') px
GROUP BY 1, 2 ORDER BY 3 DESC LIMIT 20 \g /dev/null
SELECT dx->>'code' AS icd10, px->>'code' AS cpt, count(*) AS encounters
FROM lab.encounter_doc e,
     jsonb_array_elements(e.doc->'diagnoses')  dx,
     jsonb_array_elements(e.doc->'procedures') px
GROUP BY 1, 2 ORDER BY 3 DESC LIMIT 20 \g /dev/null

\echo '== B. top diagnosis-procedure pairs - RELATIONAL (pre-computed view)'
SELECT diagnosis_code, procedure_code, visits_with_both FROM dashboard.q2_conditions_and_treatments ORDER BY visits_with_both DESC LIMIT 20 \g /dev/null
SELECT diagnosis_code, procedure_code, visits_with_both FROM dashboard.q2_conditions_and_treatments ORDER BY visits_with_both DESC LIMIT 20 \g /dev/null

\echo '== C. monthly revenue by specialty - DOCUMENT (scan + cast every doc)'
SELECT date_trunc('month', (doc->>'admitted')::date) AS month, doc->>'specialty' AS specialty,
       sum((doc->'billing'->>'charged')::numeric) AS charged
FROM lab.encounter_doc GROUP BY 1, 2 \g /dev/null
SELECT date_trunc('month', (doc->>'admitted')::date) AS month, doc->>'specialty' AS specialty,
       sum((doc->'billing'->>'charged')::numeric) AS charged
FROM lab.encounter_doc GROUP BY 1, 2 \g /dev/null

\echo '== C. monthly revenue by specialty - RELATIONAL (pre-computed view)'
SELECT * FROM dashboard.q4_revenue_by_specialty_by_month \g /dev/null
SELECT * FROM dashboard.q4_revenue_by_specialty_by_month \g /dev/null

\echo '== D. find encounters containing a diagnosis - DOCUMENT with GIN index'
SELECT count(*) FROM lab.encounter_doc WHERE doc @> '{"diagnoses":[{"code":"C50.911"}]}';
SELECT count(*) FROM lab.encounter_doc WHERE doc @> '{"diagnoses":[{"code":"C50.911"}]}';

\echo '== E. record one payment - DOCUMENT rewrites the whole encounter doc AND the patient timeline'
BEGIN;
UPDATE lab.encounter_doc SET doc = jsonb_set(doc, '{billing,paid}', to_jsonb(100.00))
WHERE encounter_key = (SELECT min(encounter_key) FROM lab.encounter_doc);
UPDATE lab.patient_timeline t SET doc = jsonb_set(t.doc, '{encounters,0,billing,paid}', to_jsonb(100.00))
WHERE t.patient_id = 700002;
ROLLBACK;
