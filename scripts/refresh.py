#!/usr/bin/env python3
"""
refresh.py - build / refresh the reporting layer by running reporting/*.sql in
order. All logic lives in those plain, commented SQL files; this runner only
sequences them, logs, and guards against overlap.

  * Each step (01..05) runs in its OWN transaction: it fully succeeds or
    leaves the previous data untouched. Every step is re-run safe.
  * pg_try_advisory_lock: a second refresh started while one is running is
    logged as 'skipped_locked' and exits, instead of overlapping.
  * reporting.refresh_log: run id, start/finish per step, status, row counts.
  * After the steps, the DQ checks run and land in dq.dq_results (same run id).

Usage
-----
  python scripts/refresh.py --db HealthCare --setup     # once per database (superuser)
  python scripts/refresh.py --db HealthCare             # nightly
  python scripts/refresh.py --db HealthCare --step 04 05 # only some steps
  python scripts/refresh.py --db HealthCare --demo-scd2 3001 205
      Proof of SCD2: as superuser, in ONE transaction that is rolled back,
      move provider 3001 to department 205, run 01+02, print the versions.
"""

import argparse
import json
import sys
import time

import psycopg
from psycopg import sql

from common import ETL_ROLE, ROOT, conninfo, load_env, read_sql
from run_dq import run_checks

LOCK_KEY = 4_204_242   # any constant; identifies "the healthtech refresh"
STEPS = sorted((ROOT / "reporting").glob("0[1-9]_*.sql"))
SETUP = ROOT / "reporting" / "00_roles_schemas.sql"

COUNT_SQL = """
SELECT n.nspname, c.relname
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname IN ('reporting', 'staging') AND c.relkind IN ('r', 'm')
  AND c.relname <> 'refresh_log'
ORDER BY 1, 2
"""


def row_counts(conn):
    """Exact row count of every staging/reporting table and materialized view."""
    return {f"{s}.{t}": conn.execute(
                sql.SQL("SELECT count(*) FROM {}.{}").format(sql.Identifier(s), sql.Identifier(t))
            ).fetchone()[0]
            for s, t in conn.execute(COUNT_SQL).fetchall()}


def log(conn, run_id, step, status, counts=None, error=None):
    conn.execute(
        """INSERT INTO reporting.refresh_log (run_id, step, status, row_counts, error, finished_at)
           VALUES (%s, %s, %s, %s, %s, CASE WHEN %s <> 'running' THEN clock_timestamp() END)
           ON CONFLICT (run_id, step) DO UPDATE
           SET status = EXCLUDED.status, finished_at = clock_timestamp(),
               row_counts = EXCLUDED.row_counts, error = EXCLUDED.error""",
        (run_id, step, status, json.dumps(counts) if counts else None, error, status))


def compare_with_previous(conn, run_id, counts):
    """Re-run proof: same source -> same row counts as the previous good run."""
    prev = conn.execute(
        "SELECT run_id, row_counts FROM reporting.refresh_log WHERE step = 'total' AND status = 'ok'"
        " AND NOT row_counts ? 'partial_steps'"          # skip --step runs: no table counts
        " AND run_id < %s ORDER BY run_id DESC LIMIT 1", (run_id,)).fetchone()
    if not prev:
        return print("   (first successful run - nothing to compare)")
    diff = {k: (prev[1].get(k), v) for k, v in counts.items() if prev[1].get(k) != v}
    print(f"   vs run {prev[0]}: " + ("IDENTICAL row counts in all "
          f"{len(counts)} tables" if not diff else f"DIFFERENT: {diff}"))


def setup(db):
    with psycopg.connect(conninfo(db, "refresh_setup", as_superuser=True), autocommit=True) as c:
        c.execute(read_sql(SETUP))
        c.execute(sql.SQL("ALTER ROLE {} LOGIN PASSWORD {}").format(
            sql.Identifier(ETL_ROLE), sql.Literal(load_env()["REPORTING_ETL_PASSWORD"])))
    print(f"setup done on {db}: roles reporting_etl + dashboard_reader, schemas staging/reporting/dq/dashboard")


def refresh(db, only_steps=None):
    with psycopg.connect(conninfo(db, "refresh"), autocommit=True) as conn:
        run_id = conn.execute("SELECT nextval('reporting.refresh_run_seq')").fetchone()[0]
        if not conn.execute("SELECT pg_try_advisory_lock(%s)", (LOCK_KEY,)).fetchone()[0]:
            log(conn, run_id, "total", "skipped_locked")
            sys.exit(f"run {run_id}: another refresh holds the lock - skipped")
        t_run = time.perf_counter()

        def step(name, work):
            """Run one step in its own transaction; log it; stop the run on failure."""
            log(conn, run_id, name, "running")
            t0 = time.perf_counter()
            try:
                with conn.transaction():              # BEGIN ... COMMIT / ROLLBACK
                    result = work()
            except Exception as e:
                log(conn, run_id, name, "failed", error=str(e))
                log(conn, run_id, "total", "failed", error=f"{name}: {e}")
                sys.exit(f"run {run_id}: {name} failed and was rolled back: {e}")
            log(conn, run_id, name, "ok", result)
            print(f"run {run_id}  {name:<16} ok  {time.perf_counter() - t0:7.1f} s")

        try:
            for f in STEPS:
                if not only_steps or any(f.name.startswith(p) for p in only_steps):
                    step(f.stem, lambda f=f: conn.execute(read_sql(f)) and None)
            if only_steps:                        # partial run: no DQ, no count comparison
                log(conn, run_id, "total", "ok", {"partial_steps": only_steps})
                return
            step("dq_checks", lambda: {"dq_results_rows": len(run_checks(conn, run_id=run_id, verbose=False))})

            counts = row_counts(conn)
            log(conn, run_id, "total", "ok", counts)
            print(f"run {run_id}  total            ok  {time.perf_counter() - t_run:7.1f} s")
            for k, v in counts.items():
                print(f"   {v:>12,}  {k}")
            compare_with_previous(conn, run_id, counts)
        finally:
            conn.execute("SELECT pg_advisory_unlock(%s)", (LOCK_KEY,))


def demo_scd2(db, provider_id, new_department_id):
    q = """SELECT p.provider_key, p.provider_id, d.department_id, d.department_name, d.hospital_name,
                  p.valid_from, p.valid_to, p.is_current, p.history_source
           FROM reporting.dim_provider p JOIN reporting.dim_department d USING (department_key)
           WHERE p.provider_id = %s ORDER BY p.valid_from"""

    def show(conn, title):
        print(f"\n{title}")
        for r in conn.execute(q, (provider_id,)).fetchall():
            print("  ", " | ".join(str(x) for x in r))

    with psycopg.connect(conninfo(db, "scd2_demo", as_superuser=True)) as conn:   # one transaction
        show(conn, "dim_provider BEFORE:")
        conn.execute("UPDATE clinical.providers SET department_id = %s WHERE provider_id = %s",
                     (new_department_id, provider_id))
        print(f"\n(clinical.providers: provider {provider_id} -> department {new_department_id}, "
              f"inside a transaction that will be rolled back)")
        for f in STEPS[:2]:                                  # 01_staging, 02_dims
            conn.execute(read_sql(f))
        show(conn, "dim_provider AFTER the daily snapshot step:")
        conn.rollback()
    print("\nRolled back: clinical, staging and dim_provider are unchanged.")


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--db", help="database (default: DB_NAME from .env)")
    ap.add_argument("--setup", action="store_true", help="run 00_roles_schemas.sql as superuser first")
    ap.add_argument("--step", nargs="+", metavar="PREFIX",
                    help="run only these steps, e.g. --step 04 05 (same transaction/lock/logging)")
    ap.add_argument("--demo-scd2", nargs=2, type=int, metavar=("PROVIDER_ID", "DEPARTMENT_ID"))
    args = ap.parse_args()
    db = args.db or load_env()["DB_NAME"]
    if args.demo_scd2:
        return demo_scd2(db, *args.demo_scd2)
    if args.setup:
        setup(db)
    refresh(db, args.step)


if __name__ == "__main__":
    main()
