# HealthTech reporting layer

**The problem.** Leadership's four monthly questions took up to 17.4 seconds on the clinical system, and slowed it down for doctors and nurses.

**What we built.** A separate, read-only **dashboard** inside PostgreSQL that answers all four questions in under half a second. It is refreshed every night, and the clinical system is never changed.

## The work, step by step

**Measure the pain → find the data problems → design → build → prove it's safe → measure again → test the alternatives → explain.**

| Step | What we did | Read |
|---|---|---|
| 1. Measure the pain | Asked the four questions on the clinical system and timed them: up to 17.4 s | [docs/1_measure_the_pain.md](docs/1_measure_the_pain.md) |
| 2. Find the data problems | 26 problems, ranked by risk, plus the holes in "readmission" | [docs/2_data_problems.md](docs/2_data_problems.md) |
| 3. Design | One row per visit in the middle, lookups around it. Two diagrams for draw.io. | [docs/3_design.md](docs/3_design.md) · [source ERD](docs/3_design_source_erd.drawio) · [reporting ERD](docs/3_design_reporting_erd.drawio) |
| 4. Build | How it works, the dashboard, the nightly refresh | [docs/4_build.md](docs/4_build.md) |
| 5. Prove it's safe | Clinical system unchanged, read-only access, safe to re-run | [docs/5_prove_its_safe.md](docs/5_prove_its_safe.md) |
| 6. Measure again | Every question under half a second | [docs/6_measure_again.md](docs/6_measure_again.md) |
| 7. Test the alternatives | Indexes on the clinical system? MongoDB? Both tested, both rejected | [docs/7_test_the_alternatives.md](docs/7_test_the_alternatives.md) |
| 8. Explain | One-page memo to Dr. Mensah, and six decision notes | [docs/8_memo_to_dr_mensah.md](docs/8_memo_to_dr_mensah.md) · [docs/8_decision_notes.md](docs/8_decision_notes.md) |

## See the four answers

In pgAdmin or DBeaver, connect to the database `HealthCare` (the `DB_NAME` you set in `.env`; the commands below assume it is `HealthCare`) and open **Schemas → dashboard → Views**:

| View | Question |
|---|---|
| `q1_readmissions_by_specialty` | Which specialties keep readmitting patients? |
| `q2_conditions_and_treatments` | What conditions and treatments go together? |
| `q3_specialty_activity_by_month` | How busy is each specialty, month by month? |
| `q4_revenue_by_specialty_by_month` | Where does the money come from? |

The views are read-only. Giving someone access is in [docs/4_build.md](docs/4_build.md).

## Folders

| Folder | Holds |
|---|---|
| `docs/` | The 8 steps above |
| `M04_Resources/` | The hospital's extract, `schema.sql` and `load.sql`, used unchanged |
| `reporting/` | The build, files `00`–`05`, run in order |
| `dq/checks/` | The data-quality checks, one per file |
| `scripts/` | `refresh.py` (nightly job), `run_dq.py` (checks), `scale_up.py` (test data) |
| `measure/` | The timing tool (`measure.py`), the report builder (`report.py`) and every timing taken (`results.csv`) |
| `experiments/` | The index and MongoDB-style tests (throwaway copy only) |

## Run it

```
# 1. Copy .env.example to .env and fill in DB_USER, DB_PASSWORD, DB_NAME=HealthCare, REPORTING_ETL_PASSWORD
#    (DB_NAME must be HealthCare, or replace HealthCare with your name in every command below)
pip install -r requirements.txt     # pinned: psycopg[binary]==3.3.9

# 2. Start PostgreSQL 16 and load the hospital's extract with its own, unchanged scripts
docker compose up -d
docker exec -w /healthtech healthtech-db sh -c 'psql -U "$POSTGRES_USER" -d HealthCare -v ON_ERROR_STOP=1 -f schema.sql -f load.sql'

# 3. Build the reporting layer, then refresh it nightly
python scripts/refresh.py --db HealthCare --setup     # once
python scripts/refresh.py --db HealthCare             # nightly
python scripts/run_dq.py  --db HealthCare             # data-quality checks on their own
```
to untracked all resoucres 
git rm -r --cached M04_Resources/data
git commit -m "Stop tracking raw data files"
git push

The full write-up of every question, how it was solved and why: [FINAL_REPORT.md](Final_README.md).
