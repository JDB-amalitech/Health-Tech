-- 00_roles_schemas.sql  - one-time setup, run as the SUPERUSER
--     python scripts/refresh.py --db <database> --setup
-- The runner then sets reporting_etl's LOGIN PASSWORD from .env.
--
-- Makes "the source stays untouched" enforceable:
--   reporting_etl may only SELECT from clinical, and owns staging, reporting,
--   dq and dashboard, where all new work lives. dashboard_reader can see
--   the dashboard schema only. See docs/8_decision_notes.md (ADR-2)
-- Safe to run again: every statement is idempotent.

-- Role (cluster-wide): create once.
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'reporting_etl') THEN
        CREATE ROLE reporting_etl LOGIN;
    END IF;
    -- Read-only group role for people who look at the answers: it can open
    -- the dashboard schema and nothing else. Give it to a person with:
    --   CREATE ROLE efua LOGIN PASSWORD '...';  GRANT dashboard_reader TO efua;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'reporting_reader')
       AND NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'dashboard_reader') THEN
        ALTER ROLE reporting_reader RENAME TO dashboard_reader;   -- earlier name
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'dashboard_reader') THEN
        CREATE ROLE dashboard_reader NOLOGIN;
    END IF;
    EXECUTE format('GRANT CONNECT ON DATABASE %I TO dashboard_reader', current_database());
    EXECUTE format('REVOKE CREATE ON DATABASE %I FROM PUBLIC', current_database());
    EXECUTE format('GRANT CONNECT ON DATABASE %I TO reporting_etl', current_database());
END $$;

-- Source: read-only.
REVOKE ALL ON SCHEMA clinical FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA clinical FROM PUBLIC;
GRANT  USAGE  ON SCHEMA clinical TO reporting_etl;
GRANT  SELECT ON ALL TABLES IN SCHEMA clinical TO reporting_etl;

-- Working layers, owned by the ETL role.
CREATE SCHEMA IF NOT EXISTS staging   AUTHORIZATION reporting_etl;
CREATE SCHEMA IF NOT EXISTS reporting AUTHORIZATION reporting_etl;
CREATE SCHEMA IF NOT EXISTS dq        AUTHORIZATION reporting_etl;
CREATE SCHEMA IF NOT EXISTS dashboard AUTHORIZATION reporting_etl;
COMMENT ON SCHEMA staging   IS 'Cleaned, de-duplicated copies of clinical data.';
COMMENT ON SCHEMA reporting IS 'Star schema + pre-computed aggregates for the four questions.';
COMMENT ON SCHEMA dq        IS 'Data-quality checks and their results.';
COMMENT ON SCHEMA dashboard IS 'Read-only answers to the four leadership questions. The only schema report users can see.';
GRANT USAGE ON SCHEMA dashboard TO dashboard_reader;

-- Operational tables, created AS reporting_etl so it owns them.
SET ROLE reporting_etl;

CREATE SEQUENCE IF NOT EXISTS reporting.refresh_run_seq;

-- One row per step per refresh run, plus a 'total' row with all row counts.
CREATE TABLE IF NOT EXISTS reporting.refresh_log (
    run_id       bigint      NOT NULL,
    step         text        NOT NULL,
    started_at   timestamptz NOT NULL DEFAULT clock_timestamp(),
    finished_at  timestamptz,
    status       text        NOT NULL CHECK (status IN ('running', 'ok', 'failed', 'skipped_locked')),
    row_counts   jsonb,
    error        text,
    PRIMARY KEY (run_id, step)
);

-- Every check result, every run: the DQ history.
CREATE TABLE IF NOT EXISTS dq.dq_results (
    run_id        bigint,                       -- NULL when run outside a refresh
    run_at        timestamptz NOT NULL DEFAULT now(),
    check_name    text        NOT NULL,
    check_item    text        NOT NULL,
    affected_rows bigint      NOT NULL,
    base_rows     bigint      NOT NULL
);
CREATE INDEX IF NOT EXISTS dq_results_run_idx ON dq.dq_results (run_id, check_name);

RESET ROLE;

-- Proof the rule holds: every column must be false except can_select_all.
SELECT has_schema_privilege('reporting_etl', 'clinical', 'CREATE')     AS can_create_in_clinical,
       bool_or(has_table_privilege('reporting_etl', c.oid, 'INSERT'))  AS can_insert,
       bool_or(has_table_privilege('reporting_etl', c.oid, 'UPDATE'))  AS can_update,
       bool_or(has_table_privilege('reporting_etl', c.oid, 'DELETE'))  AS can_delete,
       bool_and(has_table_privilege('reporting_etl', c.oid, 'SELECT')) AS can_select_all
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'clinical' AND c.relkind = 'r';
