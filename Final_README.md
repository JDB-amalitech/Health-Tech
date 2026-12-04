# HealthTech Reporting Layer: Final Report

**Author:** Joseph Danquah Botchway · **Date:** 4 December 2026 · **Database:** PostgreSQL 16, default settings

---

## 1. Summary

**The problem.** Leadership asks four questions every month. Asked directly on the clinical database, they took up to **17.4 seconds** each, and that work slowed the system doctors and nurses use to record care.

**What was built.** A separate reporting layer inside the same PostgreSQL database. It reads the clinical tables (read-only), cleans the data, stores it in a star schema, and pre-computes the four answers every night. People open four read-only **dashboard** views.

**The result.**

| | Before (clinical system) | After (dashboard) |
|---|---:|---:|
| Slowest question, ~8× today's volume | 17.4 s | **0.17 s** |
| All four questions under 1 s, even on the first run of the day | 1 of 8 timings | **8 of 8** |
| Changes made to the clinical system | n/a | **none**. Its row counts, indexes and keys are exactly as delivered |
| Data problems found and handled | "the data is fine" | **26 problems**, ranked by risk |
| Revenue reconciliation | inflated by duplicates | matches the cleaned source **to the cent** |

---

## 2. What was asked

The brief set out four leadership questions and a set of constraints.

**The four questions**

| # | Question | Dashboard view |
|---|---|---|
| Q1 | Which specialties keep readmitting patients within 30 days? | `dashboard.q1_readmissions_by_specialty` |
| Q2 | Which conditions (diagnoses) and treatments (procedures) go together? | `dashboard.q2_conditions_and_treatments` |
| Q3 | How busy is each specialty, month by month (visits and distinct patients)? | `dashboard.q3_specialty_activity_by_month` |
| Q4 | Where does the money come from, by specialty and month? | `dashboard.q4_revenue_by_specialty_by_month` |

**The constraints and success criteria**

1. Answers fast enough to pull up mid-meeting, and still fast at next year's volume.
2. **Never touch the clinical database.**
3. No new products this year: PostgreSQL 16 only, on default settings.
4. Keep each provider's department history, because compliance needs reports about the past to show where a provider was at the time.
5. A documented refresh schedule.
6. Understandable, not a black box.
7. Respond to two ideas from the team: "just add indexes" and "move to MongoDB".

---

## 3. How I solved the work: the cycle

The work was done as a cycle, not a straight line. Every step produced evidence that the next step used, and three loops send results back to earlier steps.

```mermaid
flowchart LR
    S1["1. Measure the pain<br/>time the 4 questions<br/>on the clinical system"]
    S2["2. Find the data problems<br/>20 checks, 26 findings,<br/>readmission holes"]
    S3["3. Design<br/>source ERD + star schema"]
    S4["4. Build<br/>staging → reporting → dashboard"]
    S5["5. Prove it's safe<br/>read-only, re-run safe, no money lost"]
    S6["6. Measure again<br/>same method, same data"]
    S7["7. Test the alternatives<br/>indexes vs MongoDB"]
    S8["8. Explain<br/>6 ADRs + memo"]

    S1 --> S2 --> S3 --> S4 --> S5 --> S6 --> S7 --> S8
    S6 -.->|"compare with the step 1 baseline"| S1
    S4 -.->|"every night: refresh + DQ checks"| S2
    S8 -.->|"leadership signs off the definition"| S2
```

**The loops:**
- **Measure again → measure the pain:** the "after" timings are only meaningful because they use the same method and the same data as the "before".
- **Build → data problems, every night:** the data-quality checks run after each refresh, so a new problem in tomorrow's data is caught, not just today's.
- **Explain → data problems:** the readmission definition is leadership's decision. When they sign it off, the rule in `reporting/04_aggregates.sql` and check 18 are updated to match.

### Each approach, and why it was chosen

| Step | Approach chosen | Why this approach | Alternative not chosen, and why |
|---|---|---|---|
| 1. Measure | Grow the data 10× and 30× with `scale_up.py`; time cold (first run of the day) and warm (median of 6) | The brief asks for "fast next year", which 138k rows can't show. Cold runs are what a director sees at 9 a.m. | Timing the sample only, or warm runs only: both would flatter the result |
| 2. Data problems | One SQL file per check, run nightly, ranked by Impact × Likelihood | Reproducible and auditable; leadership's attention goes to what distorts a published number | A one-off cleaning script: the problems would come back with tomorrow's data, unseen |
| 2. Data problems | **Flag** uncertain values and keep the raw value; **fix** only deterministic ones (ICD-10 dot, exact duplicates) | Guessing would invent data (e.g. sex codes `1`/`2` have no code book) | Imputing or deleting: hides the problem and can't be undone |
| 2. Readmissions | Close each definition hole one at a time and measure its effect (waterfall) | Shows leadership exactly what each choice does to the headline rate | Picking a definition silently: an 8.9% vs 5.65% difference is a business decision |
| 3. Design | Star schema, **one row per visit**, bill totals on the visit row | All four questions count or sum visits by month and specialty; billing is 1:1 for 97.7% of visits | Keeping the normalised clinical model: every question re-joins whole tables |
| 3. Design | Diagnoses and procedures in separate bridge tables, never joined to money | Joining both to a visit multiplies rows: revenue showed 465.6 M instead of 265.3 M | One wide joined table: double-counts money |
| 3. Design | Provider history as a Type 2 dimension (one row per provider per period) | Compliance needs "where was the provider at the time" | Overwriting (Type 1): loses the past, which is exactly the source system's flaw |
| 4. Build | Same PostgreSQL, separate schemas; ETL account can only read `clinical` | No new products allowed; the database itself enforces "don't touch" | A separate server or product: not allowed this year |
| 4. Build | Answers pre-computed nightly (materialized views), refreshed `CONCURRENTLY` | Data changes once a day; readers are never blocked | Computing live on every click: the 17-second problem again |
| 4. Build | Plain numbered SQL files, one transaction per step, advisory lock, run log | Readable top to bottom; a failed step leaves yesterday's answers in place | Stored procedures or an ETL tool: a black box |
| 4. Build | Integrity checked in one set-based pass after load (check 20) | Same guarantee as foreign keys, without a 47 s → tens-of-minutes load | Foreign keys on facts: checked row by row, too slow at 3× |
| 5. Prove | Re-runnable commands and privilege queries, not screenshots | Anyone can check them again, any time | "Trust us" |
| 6. Measure again | Identical tool, method and data as step 1 | Before and after are directly comparable | New benchmark: not comparable |
| 7. Alternatives | Test both ideas on a throwaway `_idx` copy; MongoDB modelled as JSONB in PostgreSQL | Evidence instead of opinion, without touching the clinical system or installing a product | Arguing from theory, or installing MongoDB: not allowed |
| 8. Explain | ADRs for engineers, a one-page memo for the director, three decisions escalated | Each reader gets what they need; business choices go to the business | One long technical document for everyone |

Sections 4 to 12 take each step in detail. Section 11 settles the indexes-vs-MongoDB disagreement, straight after the step that tested both ideas.

---

## 4. Step 1: Measure the pain

**Question.** How slow are the four questions today, and will they get worse?

**How it was solved.**
- The sample extract (138,688 visits) is too small to show real slowness, so it was grown with `scripts/scale_up.py` into two copies: `clinical_1x` (1.4 million visits, about 3× today) and `clinical_3x` (4.2 million visits, about 8× today). The hospital's own `schema.sql` and `load.sql` were used unchanged.
- Each question was written as plain SQL on the `clinical` tables, the way an analyst asks it today.
- `measure/measure.py` timed each question two ways:
  - **Cold** (first run of the day): stop PostgreSQL, clear the operating system's file cache, start again, run once.
  - **Warm** (typical): run once and discard, then run 6 times and take the median.
- Every timing was appended to `measure/results.csv`.

**Why this approach.**
- **Scaling up:** the brief asks for "still fast next year". Timings on 138k rows prove nothing about growth.
- **The scaler keeps the data's problems** (duplicates, orphans, odd codes), so the data-quality findings still hold at scale. Copies get new patient surnames so they don't show up as false duplicate patients.
- **Cold and warm:** a dashboard is often opened first thing in the morning, when nothing is in memory. Measuring only warm runs would flatter the result. The median of 6 removes one-off noise.

**Result.** 7 of 8 timings missed the 1-second target. The slowest were Q2 (17.4 s) and Q3 (16.2 s) at 3×. They are slow because a system built to record one visit at a time must read and join whole tables for every monthly question. → [docs/1_measure_the_pain.md](docs/1_measure_the_pain.md)

---

## 5. Step 2: Find the data problems

**Question.** We were told the data is "fine". Is it? And is the readmission definition complete?

**How it was solved.**
- 20 small SQL checks in `dq/checks/`, one problem each. Every check returns the same three columns: what was checked, rows affected, and rows checked.
- `scripts/run_dq.py` runs them all with a read-only account. They also run every night, and the results are kept in `dq.dq_results`.
- Each finding was scored **Risk = Impact (1–5) × Likelihood (1–5)**. Anything touching readmissions (penalties) or money scores higher.
- Each finding got a decision: **Fix**, **Flag**, **Keep**, **Exclude**, **Disclose**, or **Decide** (needs leadership).

**Why this approach.**
- **One file per check:** each finding is reproducible and auditable, and runs again every night, so a new problem in tomorrow's data is caught.
- **Risk ranking:** the list is long, and leadership's time should go to what would distort a published number.
- **Flag, don't silently fix:** where the right answer is unknown (for example sex codes `1`/`2` with no code book), guessing would invent data. The raw value is kept next to the cleaned one.

**Result: 26 problems. The top five:**

| # | Problem | Size | Decision |
|---|---|---|---|
| 1 | The "patient died" flag can't be trusted | 9,404 visits dated after the patient's recorded death | Flag every post-death visit. Raise with the source system |
| 2 | `payment_status` contradicts the amounts | 72,717 bills (53%) | Work out the status from paid vs charged. Never sum by the source label |
| 3 | Planned readmissions counted as failures | 719 of 2,590 readmissions (28%) | Not counted |
| 4 | Readmitting specialty ≠ discharging specialty | 70% of readmissions | Blame the **discharging** specialty |
| 5 | Department not recorded before July 2025 | 57,434 visits (41%) | Flag, don't guess. Department reports start 2025-07-01 |

Others: 420 duplicate bills, 252 duplicate visits, 311 bills for visits that don't exist, ICD-10 codes missing their dot (15,114 rows), 463 duplicate patient records, 180 visits discharged before admission, sex coded 10 different ways. All 26 are in the register.

**Holes in the readmission definition.** Each gap was closed one decision at a time, and its effect measured (`dq/checks/18_rh_definition_waterfall.sql`):

| Step | Readmitted / index stays | Rate |
|---|---:|---:|
| S0 naive: all closed inpatient stays | 2,590 / 29,020 | 8.92% |
| S1 drop patients who died | 2,551 / 28,433 | 8.97% |
| S2 drop the last 30 days (window not complete) | 2,504 / 27,309 | 9.17% |
| S3 planned readmissions not counted | 1,787 / 27,309 | 6.54% |
| S4 same-day return = one continuous stay | 1,519 / 27,309 | 5.56% |
| **S5 match duplicate patient records as one person** | **1,542 / 27,309** | **5.65%** |

**The definition alone moves the rate from 8.9% to 5.65%**, more than any cleaning fix. That is why it goes to leadership for sign-off (section 12). → [docs/2_data_problems.md](docs/2_data_problems.md)

---

## 6. Step 3: Design

**Question.** What is wrong with the source design, and what should the reporting model look like?

**How it was solved.** Two ERDs: one for the source as delivered, one for the new reporting layer. Both are shown below and match the live database column for column. The full-size, editable versions are the draw.io files: [docs/3_design_source_erd.drawio](docs/3_design_source_erd.drawio) and [docs/3_design_reporting_erd.drawio](docs/3_design_reporting_erd.drawio). To open one, go to [app.diagrams.net](https://app.diagrams.net) and choose **File → Open from → Device**.

### ERD 1: the source (schema `clinical`), as delivered

**Dashed lines** are links the data implies but the database **does not enforce**. There are no foreign keys at all, only the 8 primary keys.

```mermaid
erDiagram
    specialties {
        int specialty_id PK
        text specialty_name
    }
    departments {
        int department_id PK
        text department_name "repeats once per hospital"
        int hospital_id
        text hospital_name "depends on hospital_id (3NF break)"
    }
    providers {
        int provider_id PK
        text full_name
        int specialty_id "link not enforced"
        int department_id "CURRENT only: history overwritten"
        text npi
        boolean active
        date hired_at
    }
    patients {
        int patient_id PK
        text first_name
        text last_name
        date date_of_birth "70 before 1900, 28 in the future"
        text sex "coded 10 different ways"
        text city
        text region
        date registered_at
    }
    encounters {
        int encounter_id PK
        int patient_id "link not enforced: 95 orphans"
        int provider_id "link not enforced: 240 orphans"
        int department_id "NULL before 2025-07-01"
        text visit_type
        date admission_date
        date discharge_date "180 before admission, 565 NULL"
        text admission_source
        text discharge_disposition
        int specialty_id "copy written by the front end"
    }
    diagnoses {
        int diagnosis_id PK
        int encounter_id "link not enforced"
        text icd10_code "15,114 missing the dot"
        text icd10_description
        boolean is_primary
        date diagnosed_at
    }
    procedures {
        int procedure_id PK
        int encounter_id "link not enforced"
        text cpt_code
        text cpt_description
        date performed_at
        int provider_id "link not enforced"
    }
    billing {
        int billing_id PK
        int encounter_id "link not enforced: 311 orphans"
        numeric charge_amount
        text payer_type
        date billed_at
        numeric paid_amount
        text payment_status "contradicts amounts on 53%"
    }

    specialties ||..o{ providers : "specialty"
    departments ||..o{ providers : "current department"
    patients ||..o{ encounters : "visits"
    providers ||..o{ encounters : "treats"
    specialties ||..o{ encounters : "specialty copy"
    departments |o..o{ encounters : "from 2025-07-01"
    encounters ||..o{ diagnoses : "has"
    encounters ||..o{ procedures : "has"
    providers ||..o{ procedures : "performs"
    encounters ||..o{ billing : "billed (420 duplicates)"
```

### ERD 2: the reporting layer (schema `reporting`), a star schema

`fact_encounter` sits in the middle at **one row per visit**. The lookup tables (`dim_…`) sit around it. Diagnoses and procedures hang off the visit through bridge tables, kept away from the money. Every key is checked after each load by `dq/checks/20_reporting_integrity.sql`.

```mermaid
erDiagram
    fact_encounter {
        int encounter_key PK "kept source encounter_id"
        int patient_key FK
        int provider_key FK "version valid on admission"
        int specialty_key FK "discharging specialty"
        int department_key FK "-1 before 2025-07-01"
        int visit_type_key FK
        int admission_date_key FK
        int discharge_date_key FK "-1 = open stay"
        text admission_source
        text discharge_disposition
        int length_of_stay_days
        text payer_type
        numeric charge_amount "bill totals: one per visit"
        numeric paid_amount
        numeric outstanding_amount
        text payment_status "derived from the amounts"
        smallint billing_line_count
        int first_billed_date_key
        boolean dq_dates_invalid
        boolean dq_open_stay
        boolean dq_orphan_patient
        boolean dq_orphan_provider
        boolean dq_after_death
    }
    dim_patient {
        int patient_key PK
        int patient_id UK
        text person_key "same name + DOB = same person"
        text sex "Female / Male / Unknown"
        date date_of_birth
        boolean dob_is_valid
        text city
        text region
        date registered_at
    }
    dim_provider {
        int provider_key PK
        int provider_id "one row per period (Type 2)"
        text full_name
        text npi
        int specialty_key FK
        int department_key FK
        date valid_from
        date valid_to "9999-12-31 while current"
        boolean is_current
        boolean active
        date hired_at
        text history_source "fitted / daily_snapshot"
    }
    dim_specialty {
        int specialty_key PK
        int specialty_id UK
        text specialty_name
    }
    dim_department {
        int department_key PK
        int department_id UK
        text department_name
        int hospital_id
        text hospital_name
    }
    dim_visit_type {
        int visit_type_key PK
        text visit_type UK
        text label
    }
    dim_date {
        int date_key PK "yyyymmdd, -1 = unknown"
        date date
        smallint year
        smallint quarter
        smallint month
        date month_start
        smallint iso_week
        smallint day_of_week
        boolean is_weekend
    }
    dim_diagnosis {
        int diagnosis_key PK
        text icd10_code UK "normalised, with dot"
        text icd10_description
        text icd10_chapter
    }
    dim_procedure {
        int procedure_key PK
        text cpt_code UK
        text cpt_description
    }
    bridge_encounter_diagnosis {
        int encounter_key PK, FK
        int diagnosis_key PK, FK
        boolean is_primary
        int diagnosed_date_key
    }
    bridge_encounter_procedure {
        int procedure_row_id PK
        int encounter_key FK
        int procedure_key FK
        int performed_date_key
        int provider_key FK
    }
    fact_encounter_dx_px {
        int encounter_key PK, FK
        int diagnosis_key PK, FK
        int procedure_key PK, FK
        int admission_date_key
        int specialty_key
    }

    dim_patient ||--o{ fact_encounter : "patient"
    dim_provider ||--o{ fact_encounter : "provider at the time"
    dim_specialty ||--o{ fact_encounter : "specialty"
    dim_department ||--o{ fact_encounter : "department"
    dim_visit_type ||--o{ fact_encounter : "visit type"
    dim_date ||--o{ fact_encounter : "admission / discharge date"
    dim_specialty ||--o{ dim_provider : "specialty in period"
    dim_department ||--o{ dim_provider : "department in period"
    fact_encounter ||--o{ bridge_encounter_diagnosis : "diagnoses"
    dim_diagnosis ||--o{ bridge_encounter_diagnosis : "code"
    fact_encounter ||--o{ bridge_encounter_procedure : "procedures"
    dim_procedure ||--o{ bridge_encounter_procedure : "code"
    dim_provider ||--o{ bridge_encounter_procedure : "performed by"
    fact_encounter ||--o{ fact_encounter_dx_px : "dx-px pairs"
    dim_diagnosis ||--o{ fact_encounter_dx_px : "diagnosis"
    dim_procedure ||--o{ fact_encounter_dx_px : "procedure"
```

**From the star schema to the four dashboard views.** Each answer is pre-computed nightly, then shown with readable names:

```mermaid
flowchart LR
    F[fact_encounter] --> R[fact_readmission] --> Q1[dashboard.q1_readmissions_by_specialty]
    X[fact_encounter_dx_px] --> P[mv_dx_px_pairs] --> Q2[dashboard.q2_conditions_and_treatments]
    F --> V[mv_monthly_volume] --> Q3[dashboard.q3_specialty_activity_by_month]
    F --> M[mv_monthly_revenue] --> Q4[dashboard.q4_revenue_by_specialty_by_month]
    U[staging.billing_unattributed<br/>311 bills with no visit] --> M
```

### What each part is

| Part | What it is |
|---|---|
| `fact_encounter` | **One row per hospital visit**, after duplicates are removed. Bill totals sit on the same row |
| `dim_patient`, `dim_provider`, `dim_specialty`, `dim_department`, `dim_date`, `dim_visit_type`, `dim_diagnosis`, `dim_procedure` | Lookup tables with readable names. Each has an "Unknown" row (key −1) |
| `bridge_encounter_diagnosis`, `bridge_encounter_procedure` | A visit's diagnoses and procedures (many-to-many) |
| `fact_encounter_dx_px` | Every diagnosis–procedure pair per visit, built once |
| `fact_readmission`, `mv_dx_px_pairs`, `mv_monthly_volume`, `mv_monthly_revenue` | The four answers, pre-computed nightly |
| `dashboard.q1`–`q4` | Four read-only views: what people open |

**Why this approach.**
- **A star schema** suits questions that count and sum across many rows, grouped by month and specialty, which is all four questions. The clinical model is built to record one visit at a time, which is the opposite job.
- **Visit grain.** Q1 and Q3 count visits, and Q2 and Q4 hang off a visit. Billing turned out to be one bill per visit for 97.7% of visits. Of the 419 visits with two bills, 418 were exact copies. So the money belongs on the visit row, and can never be double-counted.
- **Diagnoses and procedures are kept apart from the money.** Joining both to a visit multiplies rows. Done on the source, revenue came out at 465.6 million against a true 265.3 million (1.76×).
- **"Unknown" rows** mean a visit with a missing patient or provider still counts in the totals instead of disappearing in a join.
- **Provider history (Type 2 slowly changing dimension):** `dim_provider` keeps one row per provider per period. Each visit links to the version valid on its admission date.

**How much provider history can be recovered: partially.**

| Period | Confidence | Why |
|---|---|---|
| From 2025-07-01 | High | Departments are recorded on visits. 29 of 318 providers moved, and one fitted move date per provider explains 98.5% of their visits |
| The exact day of a move | Medium | Could be a few days off |
| Before 2025-07-01 | None | Not in the data. Each provider is assumed to be in their earliest known department, labelled "assumed" |
| From now on | Complete | The nightly refresh compares every provider with yesterday and records any move |

→ [docs/3_design.md](docs/3_design.md)

---

## 7. Step 4: Build

**Question.** Build it inside PostgreSQL, without touching the clinical system, in a way people can understand.

**How it was solved.** Data flows one way, through separate schemas:

```
clinical ──read only──▶ staging ──▶ reporting ──▶ dashboard
(never changed)         (cleaned)   (star schema)  (4 read-only views)
```

| File | Does |
|---|---|
| `reporting/00_roles_schemas.sql` | Once: creates the schemas and two accounts. `reporting_etl` can only **read** `clinical`. `dashboard_reader` can only see `dashboard` |
| `reporting/01_staging.sql` | Cleans the data. Each rule is tagged with its finding number, e.g. `[#10]` ICD-10 dot fix, `[#12]` duplicate visits, `[#2]` payment status from the amounts |
| `reporting/02_dims.sql` | Lookup tables, including the provider history (fitted from visits on first load, then a daily snapshot) |
| `reporting/03_facts.sql` | The visit table and the per-visit lists |
| `reporting/04_aggregates.sql` | The four pre-computed answers and the four dashboard views |
| `reporting/05_refresh.sql` | Refreshes the answers with `REFRESH MATERIALIZED VIEW CONCURRENTLY`, so readers are never blocked |

`scripts/refresh.py` runs them in order, then the data-quality checks:
- Each step runs in **its own transaction**. A failed step rolls back, and yesterday's answers stay.
- An **advisory lock** stops two refreshes overlapping.
- Every step is logged in `reporting.refresh_log`.
- Every step **replaces** its own data, so running it twice gives the same result, not double.
- Scheduled nightly at **02:00**. It takes about 4.5 minutes at 1× and 15 minutes at 3×.

**How each question is answered**

| Question | Rule used |
|---|---|
| **Q1 Readmissions** | Index stay = a closed inpatient stay with valid dates, not `expired`, discharged at least 30 days before the extract end. Readmission = the same **person's** next inpatient admission 1–30 days later; returns after a `planned_readmission` discharge are not counted. Blame = the discharging specialty. Result in the layer: **1,539 / 27,224 = 5.65%**. This is the same rate as the waterfall; the small difference in counts comes from duplicate visits and impossible dates being removed first |
| **Q2 Conditions and treatments** | Count of visits having both a given diagnosis (normalised ICD-10, one per visit) and a given procedure. Counts only, never money |
| **Q3 Activity** | Visits and distinct patients per month × specialty × visit type. Distinct patients are counted by person and are **not additive** across months, which is stated in the view |
| **Q4 Revenue** | Charged, collected and outstanding per month × specialty, from the de-duplicated visit row. The 311 bills for visits that don't exist are kept as "Unknown", so totals match finance |

**Why this approach.**
- **Same database, separate schemas:** no new product is allowed, and the database itself then enforces "read-only on clinical", not a promise.
- **Plain numbered SQL files, no stored procedures:** anyone can read them top to bottom. This answers "not a black box".
- **Pre-computed answers:** the data changes once a day, so there is no reason to redo a 17-second calculation every time someone asks.
- **No foreign keys on the fact tables:** row-by-row checks made the load 47 s at 1× and would take tens of minutes at 3×. The same rules are checked in one pass after every load (`dq/checks/20_reporting_integrity.sql`).

→ [docs/4_build.md](docs/4_build.md)

---

## 8. Step 5: Prove it's safe

**Question.** Prove the clinical system is untouched, access is locked down, and the refresh is safe.

**How it was solved, and the results (re-checked on 4 December 2026):**

| Claim | Proof | Result |
|---|---|---|
| Clinical system unchanged | Row counts, indexes and foreign keys compared with the delivered extract | Identical: same 8 row counts, only the 8 primary-key indexes, 0 foreign keys |
| The nightly job can't change it | PostgreSQL's own privilege functions for `reporting_etl` on `clinical` | `SELECT` only. No `INSERT`/`UPDATE`/`DELETE`/`TRUNCATE`/`CREATE` |
| Dashboard users see only the dashboard | Logged in as `dashboard_reader` | 4 views open. `clinical` → `permission denied`. No access to `staging`/`reporting`/`dq` |
| Safe to run twice | Two refreshes in a row | `IDENTICAL row counts in all 25 tables` |
| Can't overlap | Second refresh started during the first | `another refresh holds the lock - skipped` |
| Provider moves recorded | `refresh.py --demo-scd2 3001 205`, rolled back | Old period closed, new period opened |
| No visit or money lost | `dq/checks/20_reporting_integrity.sql` | 0 broken links. Revenue difference = **0 cents** |

**Why this approach.** Safety claims are only worth something if they can be checked again. Each proof is a command or query anyone can re-run, and the nightly integrity check keeps proving the last one every day. → [docs/5_prove_its_safe.md](docs/5_prove_its_safe.md)

---

## 9. Step 6: Measure again

**Question.** Is it fast enough now?

**How it was solved.** The same `measure/measure.py` method (cold + warm median), on the same two data sizes, this time against the dashboard. `measure/report.py` builds the comparison table from `measure/results.csv`.

| Question | 3× clinical, warm | 3× dashboard, cold | 3× dashboard, warm |
|---|---:|---:|---:|
| Q1 Readmissions | 1.73 s | 156 ms | 170 ms |
| Q2 Conditions and treatments | 17.44 s | 177 ms | 158 ms |
| Q3 Activity | 16.16 s | 18 ms | 2.4 ms |
| Q4 Revenue | 4.37 s | 21 ms | 3.7 ms |

**Why this approach.** The same method on the same data makes before and after directly comparable.

**Result.** Every question is under half a second at both sizes, even cold. → [docs/6_measure_again.md](docs/6_measure_again.md)

---

## 10. Step 7: Test the alternatives

**Question.** Wouldn't indexes on the clinical system, or MongoDB, be simpler?

**How it was solved.** Both were **tested, not argued**, on a throwaway copy `clinical_1x_idx`. Every experiment script refuses to run on any database not ending in `_idx`.

**Indexes on the clinical system** (`experiments/02_index_camp.sql`, 9 indexes):
- None of the four questions got faster. Q2, for example, went from 4.12 s to 5.64 s. These questions read whole tables, and an index only helps find a few rows.
- Recording care got slower (`experiments/01_insert_cost.sql`, rolled back): 100,000 visit inserts went from 0.48 s to 2.10 s (**4.4× slower**). The indexes also add 203 MB.
- Only a single patient's history got faster (0.16 s → 0.03 s).

**MongoDB-style documents** (`experiments/03_patient_timeline_jsonb.sql`): built with PostgreSQL JSONB, because no new product may be installed.
- One patient's whole history: 0.5 ms as a document vs 5 ms in tables. Both are instant.
- Top diagnosis–procedure pairs: 3.6 s vs 0.15 s, **24× slower** as documents.
- Monthly revenue: 3.3 s vs 0.005 s, **about 600× slower** as documents.
- Recording one payment would mean updating money in two documents.

**Why this approach.** Measuring settles the debate with evidence. Building the document model inside PostgreSQL tested the *data model* fairly without breaking the no-new-products rule.

**Verdict.** No indexes on the clinical system, and no MongoDB. All four questions are many-patient aggregates, where tables win. → [docs/7_test_the_alternatives.md](docs/7_test_the_alternatives.md)

---

## 11. Settling the disagreement: "add indexes" vs "move to MongoDB"

The team was split between two ideas. Each side was partly right, and both shared the same misunderstanding.

### The shared misunderstanding

Both sides assumed the questions were slow because of **how the data is stored**: one side blamed missing indexes, the other blamed tables and joins. The tests show the real cause is different.

> **The questions are slow because a system built to record one visit at a time is being asked to summarise millions of visits, live, on every request, on the same server the bedside uses.**

That is a mismatch of **workload**, not of storage engine. An index or a document store can't fix it, because every one of the four questions still has to read and summarise nearly all the data. The fix is to **separate the two workloads**: leave the clinical system to record care, and answer the questions from a layer that has already done the summarising.

### What each side got right, and what it got wrong

| | "Just add indexes" | "Move to MongoDB" |
|---|---|---|
| **The belief** | Indexes will make the four questions fast | Documents avoid joins, so the questions will be fast |
| **Where it is right** | A lookup of **one patient** got 5× faster (0.16 s → 0.03 s). Indexes **inside the reporting layer** are fine and are used (`fact_encounter_patient_idx`) | Showing **one patient's whole history** is fastest as a document (0.5 ms vs 5 ms) |
| **Where it is wrong** | The four questions read whole tables, so an index doesn't help: Q2 went from 4.12 s to 5.64 s. Every index slows recording care: visit inserts became **4.4× slower**, plus 203 MB of storage | The four questions cut **across** all patients by month and specialty. Documents are 24× slower for Q2 and about 600× slower for revenue. Readmissions compare a patient's stays over time. A payment would have to be updated in two documents |
| **What it breaks** | The rule "never touch the clinical system" | The rule "no new products this year", and money stored in two places |
| **The evidence** | `experiments/01_insert_cost.sql`, `experiments/02_index_camp.sql` | `experiments/03_patient_timeline_jsonb.sql` |

### The settlement

Both ideas are kept, each in the place where it actually works:

1. **The four leadership questions** are answered from the pre-computed star schema: under 0.2 s, with no load on the clinical system.
2. **Indexes** are allowed, but only **inside the reporting layer**, where they never slow bedside work. The clinical system stays exactly as delivered.
3. **Documents**: if a single-patient timeline screen is ever needed, PostgreSQL can serve it as JSONB, using the shape already tested in `experiments/03_patient_timeline_jsonb.sql`. There is no second database to buy, run and keep in sync.

So the answer to the team is neither "indexes" nor "MongoDB". It is to use the right shape for each job, inside the one database we already have. This is recorded as ADR-6 in [docs/8_decision_notes.md](docs/8_decision_notes.md).

---

## 12. Step 8: Explain

**Question.** Explain the decisions to the people who must act on them.

**How it was solved.**
- **Six decision notes (ADRs)** in [docs/8_decision_notes.md](docs/8_decision_notes.md):
  1. Visit grain
  2. Where the layer lives
  3. What is pre-computed
  4. How the diagnosis–procedure many-to-many is handled
  5. Provider history
  6. No clinical indexes and no MongoDB
- **A one-page memo** to Dr. Efua Mensah in [docs/8_memo_to_dr_mensah.md](docs/8_memo_to_dr_mensah.md). It checks the result against each success criterion and asks for **three decisions**:
  1. Approve the readmission definition (8.9% → 5.65%).
  2. Confirm that the **discharging** specialty is held responsible.
  3. Decide whether quarterly or yearly patient counts are needed (monthly counts can't be added up).

**Why this approach.** ADRs record *why* for the next engineer. The memo is short and decision-focused for a director. The readmission definition is a business decision, not a technical one, so it is escalated rather than decided quietly.

---

## 13. What could not be verified

- **Readmissions to other hospitals** aren't in the data, so the true rate is a lower bound.
- **Planned readmissions** are recognised only from the discharge label.
- **What `expired` and the sex codes `1`, `2`, `U` really mean.** There is no code book, so they were flagged, not guessed.
- **Speed on the production server.** Timings were taken on a laptop with default settings, using scaled-up copies of the extract.
- **That 02:00 is quiet** on the clinical system. For production, a read-only replica is recommended (ADR-2).

---

## 14. Fixes made in the final review (4 December 2026)

The whole pipeline was re-run end to end on `HealthCare`: the build, the data-quality checks, refresh twice, the overlap lock and the access checks. All passed. These issues were found and fixed:

| Issue | Fix |
|---|---|
| The refresh's "same as last run" check compared against a partial `--step` run, which has no table counts, and wrongly reported `DIFFERENT` | `scripts/refresh.py` now compares only with the previous **full** run. Verified: `vs run 51: IDENTICAL` |
| `run_dq.py` wrote its results into the removed `evidence/` folder | Now writes to `dq/results/` (git-ignored). Results also stay in `dq.dq_results` |
| `measure.py` defaulted to the removed `queries/` folder and would crash | `--queries` is now required, with a clear error message |
| README and docs linked to the removed `queries/` and `evidence/` folders | Links removed. Step 5 now shows the re-checked results inline, with the queries to repeat them |
| `.env.example` pointed at a file that doesn't exist (`scripts/sql/01_roles_schemas.sql`) | Corrected to `reporting/00_roles_schemas.sql` |
| `scale_up.py` usage example wrote to folders the project doesn't use | Corrected to `M04_Resources/scale_1x/data` and `scale_3x/data` |
| README had no steps for creating `.env` or loading the data | Added: `.env`, `pip install`, loading with the hospital's own `schema.sql`/`load.sql` |

**After the code review (sloppiness report).** All results were re-checked afterwards: the refresh gave identical row counts in all 25 tables and identical results for all 113 data-quality checks.

| Review point | Fix |
|---|---|
| Unclear aliases (`pk`, `g`, `c`, `p`, `f`, `ip`, `ed`) in checks 01, 09 and 11 | Renamed to `key_counts`, `dupes`, `copies`, `prim`, `per_stay`, `has_inpatient`, `has_emergency` |
| `superuser` flag name; ETL role name written inline | `as_superuser`; role name is one documented constant `ETL_ROLE` (it is fixed by `00_roles_schemas.sql` and is not a secret) |
| Cleanup statement inside the DQ setup file | Moved to `reporting/01_staging.sql`, next to the table that replaced the old view |
| Q2 at 3× slower warm than cold | Explained in docs 1 from the saved query plans: at 3× the data doesn't fit in PostgreSQL's memory cache, so warm and cold do the same work. Numbers kept as measured |
| Check 11 counts could be misread | Header now says counts are per index stay; rows 1 and 2 are exclusive and row 3 is their sum |
| `05_refresh.sql` ordering and unique-index assumptions | Both written down as contracts; a guard stops with a clear message if a view has no unique index |
| Moving censoring window (check 16); "valid" ICD-10 means format only (check 09) | Both stated in the check headers |
| `person_key` is built from names and dates of birth | Privacy note in check 03: it stays in internal schemas, never in a dashboard view or report |
| Unpinned driver and Docker image | `requirements.txt` (`psycopg[binary]==3.3.9`); image pinned to the exact PostgreSQL 16.16 image all timings were taken on |
| Timings tied to one laptop | Test machine documented in docs 1, with how to repeat the comparison on other hardware |
| `DB_NAME` must be `HealthCare`; "17 seconds" vs the measured 17.44 s | README states it; headline is now 17.4 s everywhere |

Two review points were not changed because they are not true of the work: `reporting/00`–`04` exist (all six build files are in the repo), and `FINAL_REPORT.md` exists (it was not yet committed when the review ran).

---

## 15. Where everything is

| Folder / file | Holds |
|---|---|
| `README.md` | Overview and how to run |
| `requirements.txt` | The one Python dependency, pinned |
| `docs/1_…` to `docs/8_…` | One document per step, plus the two draw.io diagrams |
| `reporting/00`–`05` | The build, run in order |
| `dq/checks/` | 20 data-quality checks plus `_base.sql` |
| `scripts/` | `refresh.py` (nightly job), `run_dq.py` (checks), `scale_up.py` (test data), `common.py` |
| `measure/` | `measure.py` (timing), `report.py` (tables), `results.csv` (every timing) |
| `experiments/` | Index and MongoDB-style tests (throwaway copy only) |
| `M04_Resources/` | The hospital's extract and its unchanged `schema.sql` / `load.sql` |
