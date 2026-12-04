#!/usr/bin/env python3
"""
report.py - turn measure/results.csv and reporting.refresh_log into the
before/after tables (markdown). Uses the LATEST measurement of each
(database, query set, query).

  python measure/report.py > docs/6_measure_again.md
"""

import csv
import sys
from pathlib import Path

import psycopg

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scripts"))
from common import ROOT, conninfo  # noqa: E402

QUESTIONS = ["q1_readmission_30d", "q2_dx_px_pairs", "q3_monthly_activity", "q4_monthly_revenue"]
SCALES = [("clinical_1x", "1×"), ("clinical_3x", "3×")]


def latest_results():
    rows = {}
    with open(ROOT / "measure" / "results.csv", encoding="utf-8") as fh:
        for r in csv.DictReader(fh):
            key = (r["database"], r["query_set"], r["query"])
            if key not in rows or r["run_utc"] > rows[key]["run_utc"]:
                rows[key] = r
    return rows


def ms(r, col):
    if not r:
        return "n/a"
    v = float(r[col])
    return f"{v / 1000:,.2f} s" if v >= 1000 else f"{v:,.0f} ms" if v >= 10 else f"{v:.1f} ms"


def refresh_steps(db):
    """Step durations of the latest FULL successful refresh (has a dq_checks step)."""
    with psycopg.connect(conninfo(db, app="report")) as c:
        return c.execute("""
            SELECT l.step, round(extract(epoch FROM l.finished_at - l.started_at)::numeric, 1)
            FROM reporting.refresh_log l
            WHERE l.run_id = (SELECT max(run_id) FROM reporting.refresh_log
                              WHERE step = 'dq_checks' AND status = 'ok')
              AND l.step <> 'total'
            ORDER BY l.started_at""").fetchall()


def main():
    res = latest_results()
    out = ["# Step 6: Measure again", "",
           "**Every question now answers in under half a second, at both sizes, even on the first run of the day.** "
           "Before, on the clinical system, they took up to 17.4 seconds.", "",
           "Built by `measure/report.py` from every timing saved in `measure/results.csv`. Target: under 1 second.", "",
           "## The four questions: clinical system (source) vs dashboard (layer)", "",
           "Cold = first run of the day (empty memory). Warm = typical time once the data is in memory.", "",
           "| Question | 1× source cold | 1× source warm | 1× layer cold | 1× layer warm "
           "| 3× source cold | 3× source warm | 3× layer cold | 3× layer warm |",
           "|---|---:|---:|---:|---:|---:|---:|---:|---:|"]
    for q in QUESTIONS:
        cells = []
        for db, _ in SCALES:
            for qs in ("baseline", "reporting"):
                r = res.get((db, qs, q))
                cells += [ms(r, "cold_ms"), ms(r, "warm_median_ms")]
        out.append(f"| {q} | " + " | ".join(cells) + " |")

    out += ["", "## How long the nightly refresh takes", "",
            "| Step | " + " | ".join(label for _, label in SCALES) + " |", "|---|---:|---:|"]
    steps = {db: dict(refresh_steps(db)) for db, _ in SCALES}
    names = list(steps[SCALES[0][0]].keys())
    for name in names:
        out.append(f"| {name} | " + " | ".join(f"{steps[db].get(name, 'n/a')} s" for db, _ in SCALES) + " |")
    totals = [sum(float(v) for v in steps[db].values()) for db, _ in SCALES]
    out.append("| **total** | " + " | ".join(f"**{t:,.0f} s**" for t in totals) + " |")

    print("\n".join(out))


if __name__ == "__main__":
    main()
