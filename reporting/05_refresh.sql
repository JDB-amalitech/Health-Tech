-- 05_refresh.sql - refresh the pre-computed views without blocking readers.
--
-- Ordering contract: each of these four views reads ONLY tables loaded by
-- 01-03 (fact_encounter, fact_encounter_dx_px, dims, staging), never another
-- materialized view, so the order below does not matter today. A future view
-- that reads another view MUST be listed after it.
--
-- Unique-index contract: REFRESH ... CONCURRENTLY needs a UNIQUE index on the
-- view (created in 04_aggregates.sql):
--   mv_monthly_volume  -> mv_monthly_volume_uk  (month_start, specialty_key, visit_type_key)
--   fact_readmission   -> fact_readmission_uk   (index_encounter_key)
--   mv_dx_px_pairs     -> mv_dx_px_pairs_uk     (month_start, specialty_key, diagnosis_key, procedure_key)
--   mv_monthly_revenue -> mv_monthly_revenue_uk (month_start, specialty_key, payer_type, attributed)
-- The guard below stops with a clear message if one is missing.
--
-- CONCURRENTLY also needs the view to be populated already, so the very first
-- refresh of a view is a plain one.
DO $$
DECLARE
    mv text;
BEGIN
    FOREACH mv IN ARRAY ARRAY['mv_monthly_volume', 'fact_readmission', 'mv_dx_px_pairs', 'mv_monthly_revenue']
    LOOP
        IF NOT EXISTS (SELECT 1 FROM pg_index i
                       WHERE i.indrelid = format('reporting.%I', mv)::regclass
                         AND i.indisunique AND i.indpred IS NULL) THEN
            RAISE EXCEPTION 'reporting.% has no unique index: REFRESH CONCURRENTLY would fail (see 04_aggregates.sql)', mv;
        END IF;
        IF (SELECT ispopulated FROM pg_matviews WHERE schemaname = 'reporting' AND matviewname = mv) THEN
            EXECUTE format('REFRESH MATERIALIZED VIEW CONCURRENTLY reporting.%I', mv);
        ELSE
            EXECUTE format('REFRESH MATERIALIZED VIEW reporting.%I', mv);
        END IF;
    END LOOP;
END $$;

-- Fresh statistics for the next queries (cheap; tables just changed a lot).
ANALYZE reporting.fact_encounter;
ANALYZE reporting.fact_readmission;
ANALYZE reporting.mv_monthly_volume;
ANALYZE reporting.mv_dx_px_pairs;
ANALYZE reporting.mv_monthly_revenue;
