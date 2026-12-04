#!/usr/bin/env python3
"""
scale_up.py - grow the HealthTech clinical extract while keeping its structure
AND its problems, so slow designs show up and data-quality findings still hold.

How it works
------------
* Reference tables (specialties, departments, providers) are copied once,
  unchanged. A hospital that grows 20% a year sees more patients and visits,
  not 20% more specialties.
* Activity tables (patients, encounters, diagnoses, procedures, billing) are
  copied FACTOR times. Copy 0 is the original, unchanged. Copy k adds
  k * OFFSET to every ID that belongs to a scaled table, in the primary key
  AND in every foreign key that points at it, so relationships stay intact.
* Problems are preserved on purpose: values are read and written as raw text,
  so blanks stay blank, odd spellings stay odd, duplicate rows stay duplicated,
  and an orphan ID (pointing at nothing) still points at nothing after shifting.
* Patients in copies get a different last name (chosen deterministically from
  the names already in the data). Otherwise every copy would look like a
  duplicate patient and inflate that finding. Genuine duplicates in the
  original map to the same new name, so they remain duplicates in every copy.
* Same seed + same factor = identical output (reproducible, documentable).

Usage
-----
  python scale_up.py --src M04_Resources/data --dry-run
  python scale_up.py --src M04_Resources/data --out M04_Resources/scale_1x/data --factor 10
  python scale_up.py --src M04_Resources/data --out M04_Resources/scale_3x/data --factor 30

Before the first run: check CONFIG below against schema.sql. If a column name
is wrong, the script stops and prints the real column names of that CSV.
"""

import argparse
import csv
import hashlib
import json
import os
import sys
from datetime import datetime, timezone

# ---------------------------------------------------------------------------
# CONFIG - edit to match schema.sql
#   scale:        copy this table FACTOR times?
#   shift_cols:   ID columns that belong to a SCALED table (its own PK and any
#                 FK pointing at patients/encounters/...). Do NOT list FKs to
#                 providers/departments/specialties - those are not copied.
#   rename_col:   (patients only) column whose value is changed in copies so
#                 copies are not false duplicates.
#   identity_cols: columns that together identify a person, used to keep
#                 genuine duplicates together.
# ---------------------------------------------------------------------------
CONFIG = {
    "specialties": {"scale": False},
    "departments": {"scale": False},
    "providers":   {"scale": False},
    "patients": {
        "scale": True,
        "shift_cols": ["patient_id"],
        "rename_col": "last_name",
        "identity_cols": ["first_name", "last_name", "date_of_birth"],
    },
    "encounters": {"scale": True, "shift_cols": ["encounter_id", "patient_id"]},
    "diagnoses":  {"scale": True, "shift_cols": ["diagnosis_id", "encounter_id"]},
    "procedures": {"scale": True, "shift_cols": ["procedure_id", "encounter_id"]},
    "billing":    {"scale": True, "shift_cols": ["billing_id", "encounter_id"]},
}

PG_INT_MAX = 2_147_483_647  # PostgreSQL INTEGER limit


def read_csv(path):
    # newline="" + no type conversion = values come through exactly as stored
    with open(path, newline="", encoding="utf-8") as f:
        reader = csv.reader(f)
        header = next(reader)
        rows = list(reader)
    return header, rows


def col_index(table, header, cols):
    missing = [c for c in cols if c not in header]
    if missing:
        sys.exit(
            f"[{table}] column(s) {missing} not found.\n"
            f"  Real columns: {header}\n"
            f"  Fix CONFIG at the top of scale_up.py."
        )
    return [header.index(c) for c in cols]


def as_int(value):
    v = value.strip()
    if v.lstrip("-").isdigit():
        return int(v)
    return None


def shift_id(value, k, offset):
    """Shift an ID for copy k, keeping any surrounding whitespace (a possible
    data problem we must not silently fix). Blank stays blank; non-numeric IDs
    get a suffix so they stay unique."""
    if k == 0:
        return value
    v = value.strip()
    if v == "":
        return value
    n = as_int(v)
    new = str(n + k * offset) if n is not None else f"{v}-c{k}"
    return value.replace(v, new, 1)


def pick_name(pool, key, k, original):
    """Copy k gets the k-th name in a per-person rotation of the pool, so all
    copies of one person get DIFFERENT names (no fake cross-copy duplicates)."""
    s = original.strip()
    others = [n for n in pool if n.lower() != s.lower()] or pool
    base = int(hashlib.sha256(key.encode("utf-8")).hexdigest(), 16)
    choice = others[(base + k - 1) % len(others)]
    # keep the original's casing style and whitespace, so messiness survives
    if s.isupper():
        choice = choice.upper()
    elif s.islower():
        choice = choice.lower()
    return original.replace(s, choice, 1) if s else original


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--src", required=True, help="folder with the original CSVs")
    ap.add_argument("--out", help="folder to write the scaled CSVs")
    ap.add_argument("--factor", type=int, default=10,
                    help="how many times bigger (default 10)")
    ap.add_argument("--seed", default="healthtech",
                    help="changes which replacement names are picked")
    ap.add_argument("--dry-run", action="store_true",
                    help="only print current sizes and projected sizes")
    args = ap.parse_args()

    if args.factor < 1:
        sys.exit("--factor must be 1 or more")

    data = {}
    for table in CONFIG:
        path = os.path.join(args.src, f"{table}.csv")
        if not os.path.exists(path):
            sys.exit(f"Missing {path}")
        data[table] = read_csv(path)

    # One OFFSET for every scaled ID: the next power of ten above the largest
    # numeric ID, so copies are easy to recognise (e.g. 700001 -> 1700001).
    max_id = 0
    for table, cfg in CONFIG.items():
        if not cfg["scale"]:
            continue
        header, rows = data[table]
        for i in col_index(table, header, cfg["shift_cols"]):
            for r in rows:
                n = as_int(r[i]) if i < len(r) else None
                if n is not None:
                    max_id = max(max_id, abs(n))
    offset = 10 ** len(str(max_id))
    top = max_id + (args.factor - 1) * offset

    print(f"Largest ID: {max_id:,}  ->  offset per copy: {offset:,}")
    print(f"Largest ID after scaling x{args.factor}: {top:,}")
    if top > PG_INT_MAX:
        sys.exit("That exceeds PostgreSQL INTEGER. Use a smaller --factor "
                 "(the schema must stay unchanged).")

    print(f"\n{'table':<12}{'rows now':>12}{'rows after':>14}")
    for table, cfg in CONFIG.items():
        n = len(data[table][1])
        after = n * args.factor if cfg["scale"] else n
        print(f"{table:<12}{n:>12,}{after:>14,}")

    enc = len(data["encounters"][1])
    if enc:
        print(f"\nTip: to reach ~500,000 encounters (today's real size in the "
              f"brief) use --factor {max(1, round(500_000 / enc))}")

    if args.dry_run:
        return
    if not args.out:
        sys.exit("--out is required unless --dry-run")
    os.makedirs(args.out, exist_ok=True)

    # Pool of replacement last names, taken from the data itself
    p_cfg = CONFIG["patients"]
    p_header, p_rows = data["patients"]
    name_i = col_index("patients", p_header, [p_cfg["rename_col"]])[0]
    ident_i = col_index("patients", p_header, p_cfg["identity_cols"])
    pool = sorted({r[name_i].strip().title() for r in p_rows
                   if name_i < len(r) and r[name_i].strip()})

    if args.factor - 1 > len(pool) - 1:
        print(f"WARNING: only {len(pool)} distinct last names for {args.factor} "
              f"copies - some copies of one person will share a name.")

    counts = {}
    for table, cfg in CONFIG.items():
        header, rows = data[table]
        out_path = os.path.join(args.out, f"{table}.csv")
        copies = args.factor if cfg["scale"] else 1
        shift_i = col_index(table, header, cfg.get("shift_cols", []))
        written = 0
        with open(out_path, "w", newline="", encoding="utf-8") as f:
            w = csv.writer(f)
            w.writerow(header)
            for k in range(copies):
                for r in rows:
                    new = list(r)
                    for i in shift_i:
                        if i < len(new):
                            new[i] = shift_id(new[i], k, offset)
                    if table == "patients" and k > 0 and pool and name_i < len(new):
                        ident = "|".join(r[i].strip().lower() for i in ident_i if i < len(r))
                        new[name_i] = pick_name(pool, f"{args.seed}|{ident}", k, r[name_i])
                    w.writerow(new)
                    written += 1
        counts[table] = written
        print(f"wrote {out_path}  ({written:,} rows)")

    manifest = {
        "created_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "source": os.path.abspath(args.src),
        "factor": args.factor,
        "seed": args.seed,
        "id_offset_per_copy": offset,
        "row_counts": counts,
        "config": CONFIG,
    }
    with open(os.path.join(args.out, "scale_manifest.json"), "w") as f:
        json.dump(manifest, f, indent=2)
    print(f"\nManifest: {os.path.join(args.out, 'scale_manifest.json')}")


if __name__ == "__main__":
    main()
