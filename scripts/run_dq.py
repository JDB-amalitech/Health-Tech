#!/usr/bin/env python3
"""
run_dq.py - run the saved data-quality checks (dq/checks/*.sql).

Contract for every check file: it returns rows of
    check_item text, affected_rows bigint, base_rows bigint
Files starting with "_" are setup (shared views in the dq schema) and run
first. Results go to the dq.dq_results table (history) and, when run from the
command line, also to evidence/dq/<db>_<utc>/. Runs as reporting_etl, which
can only read clinical. The refresh runner (refresh.py) calls run_checks().

Usage
-----
  python scripts/run_dq.py                     # original extract (DB_NAME in .env)
  python scripts/run_dq.py --db clinical_1x --only 05
"""

import argparse
import json
import time

import psycopg

from common import conninfo, load_env, read_sql, run_dir, sql_files

CHECKS = "dq/checks"


def run_checks(conn, run_id=None, only=None, verbose=True):
    """Run setup + checks on an open connection; store and return the results."""
    files = sql_files(CHECKS)
    results = []
    for f in files:
        if f.name.startswith("_"):
            conn.execute(read_sql(f))
            continue
        if only and not f.name.startswith(only):
            continue
        t0 = time.perf_counter()
        rows = conn.execute(read_sql(f)).fetchall()
        if verbose:
            print(f"\n{f.stem}  ({(time.perf_counter() - t0) * 1000:.0f} ms)")
        for item, affected, base in rows:
            affected, base = int(affected or 0), int(base or 0)  # SUM() returns numeric
            pct = 100.0 * affected / base if base else 0.0
            if verbose:
                print(f"   {affected:>10,} / {base:<10,} {pct:6.2f}%  {item}")
            results.append({"check": f.stem, "item": item, "affected": affected,
                            "base": base, "pct": round(pct, 2)})
    with conn.cursor() as cur:
        cur.executemany(
            "INSERT INTO dq.dq_results (run_id, check_name, check_item, affected_rows, base_rows)"
            " VALUES (%s, %s, %s, %s, %s)",
            [(run_id, r["check"], r["item"], r["affected"], r["base"]) for r in results])
    return results


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--db", help="database (default: DB_NAME from .env, the original extract)")
    ap.add_argument("--only", help="run only checks whose file name starts with this")
    ap.add_argument("--out", default="evidence/dq")
    args = ap.parse_args()

    db = args.db or load_env()["DB_NAME"]
    with psycopg.connect(conninfo(db, app="run_dq"), autocommit=True) as conn:
        results = run_checks(conn, only=args.only)

    out_dir, stamp = run_dir(args.out, db)
    (out_dir / "results.json").write_text(
        json.dumps({"database": db, "run_utc": stamp, "results": results}, indent=2), encoding="utf-8")
    lines = [f"# DQ results - {db} ({stamp})", "",
             "| Check | Item | Affected | Base | % |", "|---|---|---:|---:|---:|"]
    lines += [f"| {r['check']} | {r['item']} | {r['affected']:,} | {r['base']:,} | {r['pct']:.2f} |"
              for r in results]
    (out_dir / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"\nResults: {out_dir}")


if __name__ == "__main__":
    main()
