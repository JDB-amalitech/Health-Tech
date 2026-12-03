-- 05_refresh.sql - refresh the pre-computed views without blocking readers.
-- CONCURRENTLY needs the view to be populated already, so the very first
-- refresh of a view is a plain one. Order matters: none depends on another.
DO $$
DECLARE
    mv text;
BEGIN
    FOREACH mv IN ARRAY ARRAY['mv_monthly_volume', 'fact_readmission', 'mv_dx_px_pairs', 'mv_monthly_revenue']
    LOOP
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
