#!/usr/bin/env python3
"""
measure.py - time the four questions honestly (cold + warm), before and after.

For every <folder>/*.sql file given with --queries (one query per file; the
folder name becomes the query set, e.g. baseline = plain SQL on clinical,
reporting = SELECT * FROM dashboard.q<n>_...), on one database:

  1. COLD run   : stop PostgreSQL, drop the OS page cache inside Docker's Linux
                  VM, start PostgreSQL, then run the query once and time it.
                  Both caches (shared_buffers and the kernel page cache) are
                  empty, so the data really comes from disk.
  2. WARM runs  : run it once more and throw that run away, then run it
                  --warm times (default 6) and keep the MEDIAN.
  3. EXPLAIN    : EXPLAIN (ANALYZE, BUFFERS) once warm and (by default) once
                  after another cold reset. "shared read" = blocks from outside
                  PostgreSQL's cache (disk or OS cache), "shared hit" = blocks
                  already in shared_buffers.

Everything runs as reporting_etl (SELECT-only on clinical), so timing cannot
change the source.

Cold-cache method (written into every result file):
  compose-stop+drop_caches (default)
      docker compose stop db
      docker run --rm --privileged alpine sh -c 'sync; echo 3 > /proc/sys/vm/drop_caches'
      docker compose start db  (and wait until it accepts connections)
    On Docker Desktop for Windows all containers share one Linux kernel (the
    WSL2 VM), and the pgdata volume lives on that VM's disk. Dropping caches
    from a privileged container empties exactly the cache that holds the data
    files, without restarting Docker Desktop.
  compose-restart
      docker compose restart db only. Clears shared_buffers but NOT the OS
      cache, so "cold" is flattered. Use only if the privileged container is
      not allowed; then restart Docker Desktop by hand between cold runs.

Usage
-----
  python measure/measure.py --db clinical_1x --queries <folder>/baseline <folder>/reporting
  python measure/measure.py --db clinical_3x --queries <folder>/reporting --only q1
Each query appends one row to measure/results.csv; plans go to measure/plans/.
"""

import argparse
import csv
import re
import statistics
import subprocess
import sys
import time

import psycopg

sys.path.insert(0, str(__import__("pathlib").Path(__file__).resolve().parent.parent / "scripts"))
from common import ROOT, conninfo as make_conninfo, read_sql, run_dir, sql_files, wait_ready  # noqa: E402

DROP_CACHES = ["docker", "run", "--rm", "--privileged", "alpine:3.20",
               "sh", "-c", "sync; echo 3 > /proc/sys/vm/drop_caches"]


def sh(cmd):
    r = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit(f"command failed: {' '.join(cmd)}\n{r.stdout}\n{r.stderr}")
    return r.stdout


def cold_reset(method, conninfo):
    if method == "compose-restart":
        sh(["docker", "compose", "restart", "db"])
    else:
        sh(["docker", "compose", "stop", "db"])
        sh(DROP_CACHES)
        sh(["docker", "compose", "start", "db"])
    wait_ready(conninfo)


def connect(conninfo, timeout_s):
    conn = psycopg.connect(conninfo, autocommit=True)
    if timeout_s:
        conn.execute(f"SET statement_timeout = '{int(timeout_s)}s'")
    return conn


def run_timed(conn, sql):
    t0 = time.perf_counter()
    cur = conn.execute(sql)
    rows = cur.fetchall()
    return (time.perf_counter() - t0) * 1000.0, len(rows)


def explain(conn, sql):
    cur = conn.execute("EXPLAIN (ANALYZE, BUFFERS, SETTINGS) " + sql)
    text = "\n".join(r[0] for r in cur.fetchall())
    # First "Buffers:" line belongs to the top plan node = totals for the query.
    m = re.search(r"Buffers: shared(?: hit=(\d+))?(?: read=(\d+))?", text)
    hit = int(m.group(1) or 0) if m else 0
    read = int(m.group(2) or 0) if m else 0
    exec_ms = re.search(r"Execution Time: ([\d.]+) ms", text)
    return text, hit, read, float(exec_ms.group(1)) if exec_ms else None


CSV_FIELDS = ["run_utc", "database", "encounters_rows", "query_set", "query", "rows_returned",
              "cold_ms", "warm_median_ms", "warm_min_ms", "warm_max_ms", "budget_ms", "within_budget",
              "cold_shared_hit", "cold_shared_read", "warm_shared_hit", "warm_shared_read",
              "cold_method", "shared_buffers", "work_mem"]


def measure_one(conninfo, sql, name, args, plan_dir):
    cold_reset(args.cold_method, conninfo)
    with connect(conninfo, args.timeout_s) as c:
        cold_ms, nrows = run_timed(c, sql)
    with connect(conninfo, args.timeout_s) as c:
        run_timed(c, sql)                                     # first warm run: discarded
        warm = [run_timed(c, sql)[0] for _ in range(args.warm)]
        warm_plan, w_hit, w_read, _ = explain(c, sql)
    (plan_dir / f"{name}_explain_warm.txt").write_text(warm_plan, encoding="utf-8")
    c_hit = c_read = None
    if not args.no_cold_explain:
        cold_reset(args.cold_method, conninfo)
        with connect(conninfo, args.timeout_s) as c:
            cold_plan, c_hit, c_read, _ = explain(c, sql)
        (plan_dir / f"{name}_explain_cold.txt").write_text(cold_plan, encoding="utf-8")
    median = statistics.median(warm)
    print(f"   {name:<28} cold {cold_ms:9.1f} ms   warm median {median:9.1f} ms  "
          f"({'within' if median <= args.budget_ms else 'OVER'} {args.budget_ms:.0f} ms)")
    return {"rows_returned": nrows, "cold_ms": round(cold_ms, 1), "warm_median_ms": round(median, 1),
            "warm_min_ms": round(min(warm), 1), "warm_max_ms": round(max(warm), 1),
            "within_budget": median <= args.budget_ms,
            "cold_shared_hit": c_hit, "cold_shared_read": c_read,
            "warm_shared_hit": w_hit, "warm_shared_read": w_read}


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--db", required=True, help="clinical_1x or clinical_3x")
    ap.add_argument("--queries", nargs="+", required=True,
                    help="one or more folders of .sql files (one query per file)")
    ap.add_argument("--only", help="run only files whose name starts with this")
    ap.add_argument("--warm", type=int, default=6, help="warm runs kept (5-7)")
    ap.add_argument("--budget-ms", type=float, default=1000.0,
                    help="latency budget; 1000 ms = can be pulled up mid-meeting")
    ap.add_argument("--cold-method", choices=["compose-stop+drop_caches", "compose-restart"],
                    default="compose-stop+drop_caches")
    ap.add_argument("--no-cold-explain", action="store_true",
                    help="skip the second cold reset used for the cold EXPLAIN")
    ap.add_argument("--timeout-s", type=int, default=0, help="statement_timeout, 0 = none")
    ap.add_argument("--csv", default="measure/results.csv")
    args = ap.parse_args()

    conninfo = make_conninfo(args.db, app="measure")
    plan_dir, stamp = run_dir("measure/plans", args.db)
    wait_ready(conninfo)
    with connect(conninfo, 0) as c:
        settings = {k: c.execute(f"SHOW {k}").fetchone()[0] for k in ("shared_buffers", "work_mem")}
        enc_rows = c.execute("SELECT count(*) FROM clinical.encounters").fetchone()[0]

    csv_path = ROOT / args.csv
    new_file = not csv_path.exists()
    with open(csv_path, "a", newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=CSV_FIELDS)
        if new_file:
            w.writeheader()
        for folder in args.queries:
            query_set = folder.rstrip("/").split("/")[-1]
            print(f"\n== {query_set} on {args.db} ({enc_rows:,} encounters)")
            for f in sql_files(folder, args.only):
                r = measure_one(conninfo, read_sql(f), f"{query_set}_{f.stem}", args, plan_dir)
                w.writerow({"run_utc": stamp, "database": args.db, "encounters_rows": enc_rows,
                            "query_set": query_set, "query": f.stem, "budget_ms": args.budget_ms,
                            "cold_method": args.cold_method, **settings, **r})
                fh.flush()
    print(f"\nAppended to {csv_path}; plans in {plan_dir}")


if __name__ == "__main__":
    main()
