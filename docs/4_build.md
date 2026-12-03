# Step 4: Build

## How the reporting layer works

Everything lives in the same PostgreSQL database, in separate areas (schemas). Data only flows one way, left to right:

```
 clinical  ──read only──▶  staging  ──▶  reporting  ──▶  dashboard
 (hospital system,          (cleaned       (the design      (4 read-only views:
  never changed)             copies)        from step 3)     what people open)
```

| Area | What happens there | Who can see it |
|---|---|---|
| `clinical` | The hospital's own tables. **Only ever read.** | The nightly job (read only) |
| `staging` | Cleaned copies: duplicates removed, codes fixed, problems flagged | The nightly job |
| `reporting` | The visit table, lookup tables and pre-computed answers | The nightly job |
| `dq` | Data-quality check results from every night | The nightly job |
| `dashboard` | **The four answers, with readable names** | Anyone given `dashboard_reader` |

## The dashboard: the four answers

| View | Answers | One row per |
|---|---|---|
| `dashboard.q1_readmissions_by_specialty` | Which specialties keep readmitting patients | month × discharging specialty |
| `dashboard.q2_conditions_and_treatments` | Which conditions and treatments go together | diagnosis × procedure |
| `dashboard.q3_specialty_activity_by_month` | How busy each specialty is | month × specialty × visit type (outpatient, inpatient, emergency) |
| `dashboard.q4_revenue_by_specialty_by_month` | Where the money comes from | month × specialty |

**They are read-only.** A dashboard user can open these four views and nothing else: not the clinical tables, not the working areas. Tested: [evidence/refresh_proofs/access_test.txt](../evidence/refresh_proofs/access_test.txt).

**To give someone access** (run once by the database administrator):

```sql
CREATE ROLE efua LOGIN PASSWORD 'choose-a-password';
GRANT dashboard_reader TO efua;
```

**To look at it:** in pgAdmin or DBeaver, connect to the database `HealthCare` and open **Schemas → dashboard → Views**. Right-click a view, then **View/Edit Data**. Excel and Power BI can connect to the same views.

Q3 note: don't add "distinct patients" across months. One person can visit in several months, so the total would count them more than once.

## The build files (run in this order)

| File | Does |
|---|---|
| [reporting/00_roles_schemas.sql](../reporting/00_roles_schemas.sql) | Once only: creates the areas and the two accounts (the read-only nightly job, and dashboard readers) |
| [reporting/01_staging.sql](../reporting/01_staging.sql) | Cleans the data. Each rule names the problem number from step 2. |
| [reporting/02_dims.sql](../reporting/02_dims.sql) | Lookup tables, including provider history |
| [reporting/03_facts.sql](../reporting/03_facts.sql) | The visit table and the per-visit lists |
| [reporting/04_aggregates.sql](../reporting/04_aggregates.sql) | The pre-computed answers and the **dashboard views** |
| [reporting/05_refresh.sql](../reporting/05_refresh.sql) | Recalculates the answers without blocking anyone reading them |

[scripts/refresh.py](../scripts/refresh.py) runs them in order, then runs the data-quality checks.

## The nightly refresh

```
python scripts/refresh.py --db HealthCare --setup      # once per database
python scripts/refresh.py --db HealthCare              # every night
```

- **When:** every night at 02:00, before anyone opens a report. On Windows:
  ```
  schtasks /Create /TN "HealthTech nightly refresh" /SC DAILY /ST 02:00 /TR "<path>\.venv\Scripts\python.exe <path>\scripts\refresh.py --db HealthCare"
  ```
- **Safe to run twice:** every step replaces its own data, so a second run gives the same result, not double.
- **Can't overlap:** if one refresh is still running, a second one stops straight away.
- **If something fails:** that step is undone, yesterday's answers stay in place, and the error is written to the run log. Fix it and run again.
- **Morning check:**
  ```sql
  SELECT step, status, finished_at - started_at AS took
  FROM reporting.refresh_log
  WHERE run_id = (SELECT max(run_id) FROM reporting.refresh_log);
  ```
  Every step should say `ok`.
- **How long it takes:** about 4.5 minutes at 1× and 15 minutes at 3× ([6_measure_again.md](6_measure_again.md)).
