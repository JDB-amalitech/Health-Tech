# Step 5: Prove it's safe

Each claim below was checked on the database itself, and can be re-checked with the command or query shown. Last re-checked on 4 December 2026 against `HealthCare`.

| Claim | How we proved it | Result |
|---|---|---|
| **The clinical system was never changed** | Compared the clinical tables with the original extract after all the work: row counts, indexes and foreign keys | Identical: same row counts as delivered (table below), still only the 8 primary-key indexes, still 0 foreign keys |
| **The nightly job can't change it** | Asked PostgreSQL what `reporting_etl` may do in `clinical` (`has_table_privilege`, `has_schema_privilege`) | Can `SELECT`. Cannot `INSERT`, `UPDATE`, `DELETE`, `TRUNCATE` or `CREATE` |
| **Dashboard users only see the dashboard** | As `dashboard_reader`: opened the four views, then tried `clinical.encounters` | Views open (288, 300, 864 and 312 rows). `clinical` → `permission denied for schema clinical`. No access to `staging`, `reporting` or `dq`. No write rights on the views |
| **Running the refresh twice gives the same result** | Ran `scripts/refresh.py` twice in a row. It compares row counts in all 25 tables with the previous full run | `vs run 50: IDENTICAL row counts in all 25 tables` |
| **Two refreshes can't run at once** | Started a second refresh while one was running | The second stopped: `run 52: another refresh holds the lock - skipped` |
| **A provider move is recorded** | Moved provider 3001 to department 205 inside a test transaction, rebuilt the lookups, then rolled it all back | Old period closed the day before, new period opened today (run on 2 December 2026) |
| **No visit or money is lost** | Nightly check [dq/checks/20_reporting_integrity.sql](../dq/checks/20_reporting_integrity.sql), stored in `dq.dq_results` | 0 broken links. The 240 visits whose provider doesn't exist sit on the "Unknown provider" row, as designed. Revenue difference vs the cleaned source: **0 cents** |

## Clinical row counts after all the work

| Table | Rows delivered | Rows now |
|---|---:|---:|
| billing | 136,612 | 136,612 |
| departments | 33 | 33 |
| diagnoses | 255,612 | 255,612 |
| encounters | 138,688 | 138,688 |
| patients | 40,520 | 40,520 |
| procedures | 126,377 | 126,377 |
| providers | 318 | 318 |
| specialties | 12 | 12 |

## How to re-check

```
python scripts/refresh.py --db HealthCare                       # run twice: the 2nd says IDENTICAL
python scripts/refresh.py --db HealthCare --demo-scd2 3001 205  # provider move, rolled back
```

```sql
-- What may each account do in clinical? Every column but read_clinical must be false.
SELECT r.rolname,
       has_schema_privilege(r.rolname, 'clinical', 'CREATE')                             AS create_in_clinical,
       bool_or(has_table_privilege(r.rolname, c.oid, 'INSERT,UPDATE,DELETE,TRUNCATE'))  AS write_clinical,
       bool_and(has_table_privilege(r.rolname, c.oid, 'SELECT'))                        AS read_clinical
FROM (VALUES ('reporting_etl'), ('dashboard_reader')) r(rolname)
CROSS JOIN pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'clinical' AND c.relkind = 'r'
GROUP BY 1, 2;

-- Did anything lose a visit or a cent?
SELECT check_item, affected_rows, base_rows
FROM dq.dq_results
WHERE check_name = '20_reporting_integrity'
  AND run_id = (SELECT max(run_id) FROM dq.dq_results);
```
