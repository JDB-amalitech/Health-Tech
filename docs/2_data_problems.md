# Step 2: Find the data problems

**We were told the data was "fine". It isn't: 26 problems, ranked below by risk.**

**The five that matter most:**
1. **The "patient died" flag can't be trusted.** 9,404 visits are dated after the patient's recorded death.
2. **Payment status is wrong on half of all bills.** Revenue is now worked out from the amounts, not the label.
3. **Duplicate bills** made revenue look bigger. They are removed, and revenue now matches to the cent.
4. **Department wasn't recorded for the first 10 months.** Department reports start in July 2025.
5. **The readmission definition has holes.** Filling them moves the rate from 8.9% to 5.65%, so leadership must agree the definition first.

## How we found them

- Each check is one small SQL file in [dq/checks/](../dq/checks/), numbered 01–20. Each file says what it looks for and returns how many rows are affected.
- `python scripts/run_dq.py --db HealthCare` runs them all, using an account that can only read. The checks also run every night, and the results are kept in the table `dq.dq_results`.
- Counts come from the original extract (138,688 visits), not the scaled-up copies.

**Risk** = how badly it would distort a leadership number (1–5) × how sure we are it is real and common (1–5). Anything touching readmissions (penalties) or money scores higher.

## Findings register, ranked by risk

| # | Finding | Detected by | Rows affected | Qs | Decision | Impact × Likelihood = Risk |
|---:|---|---|---|---|---|---|
| 1 | **Death flag is unreliable.** Patients have encounters dated after their own `expired` encounter. | `dq/checks/14_rh_death.sql` | **9,404 encounters** (6.8%); 1,815 of 2,515 "dead" patients (72%) | Q1, Q3 | **Flag.** Still drop `expired` index stays from the denominator (587), but mark every post-death encounter `dq_after_death`. Raise with the source system: `expired` may be recorded on the wrong encounter, or mean something else. | 5 × 5 = **25** |
| 2 | **`payment_status` contradicts the amounts.** 36,256 rows say `paid` but are under-paid, 22,583 say `outstanding` but money was received, and 13,878 say `partially_paid` but are paid zero or in full. | `dq/checks/07_nonpositive_billing.sql` | **72,717 billing rows** (53%) | Q4 | **Fix in staging.** Derive the status from `paid_amount` vs `charge_amount`. Keep the source value as `source_payment_status`. Never sum revenue by the source status. | 5 × 5 = **25** |
| 3 | **Planned readmissions are counted as failures.** | `dq/checks/12_rh_planned.sql` | 1,727 index stays are discharged as `planned_readmission`; **719 of 2,590 readmissions (28%)** follow one | Q1 | **Exclude from the numerator** (definition). | 5 × 5 = **25** |
| 4 | **Readmitting and discharging specialty differ.** | `dq/checks/15_rh_specialty_blame.sql` | **1,807 of 2,590 readmissions (70%)** | Q1, Q3 | **Decide and state it.** Attribute to the **discharging** specialty (the one accountable for the discharge). Show the readmitting specialty as a secondary cut. | 4 × 5 = **20** |
| 5 | **Last 30 days are censored.** | `dq/checks/16_rh_censored_window.sql` | **1,145 index stays** (3.9%) | Q1 | **Exclude** stays discharged within 30 days of the extract end from the denominator, and roll the window forward on each refresh. | 4 × 5 = **20** |
| 6 | **Department missing before the upgrade.** `department_id` is NULL for every encounter before 2025-07-01, and for none after. | `dq/checks/10_provider_department_specialty.sql` | **57,434 encounters** (41%) | Q4, Q3 | **Flag, do not impute.** Department views start on 2025-07-01. Use `encounters.specialty_id` (always filled) for attribution over the full period. Don't back-fill from `providers.department_id`: that is the current department only, and differs on 3,649 post-upgrade encounters. | 4 × 5 = **20** |
| 7 | **Orphan billing.** Billing rows point at encounters that do not exist. | `dq/checks/02_orphans.sql` | **311 rows, 636,178 charged** (0.24% of money) | Q4 | **Keep, as "unattributed".** Include them in total revenue so totals reconcile with finance, but they cannot be split by department or specialty. | 4 × 5 = **20** |
| 8 | **Duplicate billing rows.** Exact copies of a bill exist under a second `billing_id`. | `dq/checks/01_duplicate_keys.sql`, `dq/checks/08_billing_cardinality.sql` | **420 extra rows**; 419 encounters have 2+ bills, and only 1 of them is a genuine split bill | Q4 | **Fix.** Keep one row per identical bill. Revenue grain = **one row per encounter**, summed before joining (billing is 1:1 for 97.7% of encounters). | 4 × 5 = **20** |
| 9 | **Emergency returns are not readmissions.** If they counted, the rate would jump from 8.9% to 14.1%. | `dq/checks/11_rh_followup_visit_type.sql` | 1,501 index stays have an ED return but no inpatient readmission | Q1 | **Definition:** inpatient-to-inpatient only. Report ED returns within 30 days as a separate measure. | 4 × 5 = **20** |
| 10 | **ICD-10 codes missing the dot** (`N183` instead of `N18.3`). 17 of the 37 code strings are variants of another code. | `dq/checks/09_codes.sql` | **15,114 diagnoses** (5.9%) | Q2 | **Fix.** Normalise to the dotted form. This is deterministic, and every variant maps to exactly one real code. | 4 × 5 = **20** |
| 11 | **Same-day "readmissions"** are likely transfers or one continuous stay. | `dq/checks/13_rh_same_day_transfer.sql` | **330 of 2,590 readmissions** (12.7%); 104 follow a `transferred` discharge | Q1 | **Definition:** a return on the discharge day is a continuation, not a readmission. | 4 × 4 = **16** |
| 12 | **Duplicate encounters.** The same patient, provider, type, dates, source and disposition appear under 2+ IDs. | `dq/checks/01_duplicate_keys.sql` | **252 extra encounters** | Q1, Q3 | **Fix.** Keep the lowest `encounter_id`. Keep a map from the dropped IDs to the kept one, so their diagnoses and bills are not lost. | 3 × 5 = **15** |
| 13 | **Discharge before admission.** | `dq/checks/05_impossible_dates.sql` | **180 encounters** | Q1, Q3 | **Flag.** Exclude them from length of stay and from index stays (the window is undefined). Do not swap the dates. | 3 × 5 = **15** |
| 14 | **Same diagnosis code twice on one encounter.** | `dq/checks/01_duplicate_keys.sql` | **2,100 extra rows** (0.8%) | Q2 | **Fix.** Use distinct (encounter, normalised code) before counting combinations. | 3 × 5 = **15** |
| 15 | **Duplicate people.** The same name and date of birth appear under 2+ `patient_id`s. | `dq/checks/03_duplicate_people.sql`, `dq/checks/17_rh_duplicate_patients.sql` | 463 extra patient IDs (925 records, 3,272 encounters); **26 readmissions hidden** | Q1, Q3 | **Flag and link.** Build a `person_key`. Count distinct patients and readmissions by person, and keep `patient_id` for traceability. Don't merge in place: name + DOB can be a true coincidence. | 3 × 4 = **12** |
| 16 | **Inpatient stays never closed.** | `dq/checks/06_missing_discharge.sql` | **450 inpatient** encounters have a NULL discharge; 296 of them were admitted 60+ days before the extract end. Also 115 ED encounters (43 older than 2 days). | Q1, Q3 | **Keep, flag `open_stay`.** The recent ones may be genuine current admissions. Exclude them from index stays and length of stay. Report the stale ones to the source. | 3 × 4 = **12** |
| 17 | **2+ primary diagnoses on one encounter.** | `dq/checks/09_codes.sql` | **1,515 encounters** (1.1%) | Q2 | **Flag.** Combinations use all diagnoses. Where a single primary is needed, take the earliest `diagnosed_at`, then the lowest `diagnosis_id`, and document the rule. | 3 × 4 = **12** |
| 18 | **Overpayments and negative charges.** | `dq/checks/07_nonpositive_billing.sql` | **577** rows paid more than charged; **141** negative charges; no zero charges | Q4 | **Keep, flag.** These may be refunds or adjustments. Never delete them. Show them as a separate line. | 3 × 4 = **12** |
| 19 | **Readmissions to other hospitals are invisible.** | (not observable) | 11,189 encounters arrive by `transfer`, so outside flows exist | Q1 | **Disclose.** The rate is a lower bound for this hospital group. | 4 × 3 = **12** |
| 20 | **Encounters with no billing and no diagnoses.** | `dq/checks/08_billing_cardinality.sql` | **2,806 encounters** (2.0%) | Q4, Q2 | **Flag.** Possibly unbilled or not yet coded. Keep them in activity counts. They are zero revenue, not missing revenue. | 3 × 3 = **9** |
| 21 | **Orphan encounters.** Some encounters point at patients or providers that do not exist. | `dq/checks/02_orphans.sql` | **95** missing a patient; **240** missing a provider | Q1, Q3 | **Keep with an "unknown" member.** Use left joins only, so these rows don't vanish from totals. | 2 × 5 = **10** |
| 22 | **Encounter specialty ≠ provider specialty.** | `dq/checks/10_provider_department_specialty.sql` | **1,397 encounters** (1.0%); 2,681 where the department name ≠ the encounter specialty | Q3 | **Keep.** Use the encounter's own `specialty_id` (recorded at the time). The provider's specialty is the current value only. | 2 × 5 = **10** |
| 23 | **Impossible birth dates.** | `dq/checks/05_impossible_dates.sql` | 139 encounters before birth; 28 DOBs after the extract end; 70 before 1900; 1,645 registered before birth | Q3 (age cuts) | **Flag.** Set the derived age to NULL when the DOB is impossible. Keep the raw DOB. | 2 × 4 = **8** |
| 24 | **Diagnoses or procedures dated outside their encounter.** | `dq/checks/05_impossible_dates.sql` | 314 diagnoses, 271 procedures | Q2 | **Keep, flag.** They still belong to the encounter for combinations. | 2 × 4 = **8** |
| 25 | **`patients.sex` coded 10 ways:** `F` / `f` / `Female`, `M` / `m` / `Male`, `1`, `2`, `U` and blank. | `dq/checks/04_inconsistent_labels.sql` | 33,735 not canonical (83%); **13,487 unusable** (33%) | (none of the four) | **Fix.** Map `F`/`f` → Female and `M`/`m` → Male. `1`, `2`, `U` and blank → Unknown: there is no code book, so guessing is unsafe. | 1 × 5 = **5** |
| 26 | **Lowercase snake_case labels** (`home_health`, `self_pay`). `NHIS` is upper case. | `dq/checks/04_inconsistent_labels.sql` | 0 rows split into extra categories | Q1, Q4 | **Keep** the codes. Add display labels in the reporting layer. | 1 × 5 = **5** |

**Checked and clean:**
- No duplicate primary keys.
- No duplicate procedures.
- No orphan diagnoses or procedures.
- Every provider's specialty matches their department.
- Every CPT code is 5 digits with one description.
- Every ICD code has one description.
- No zero or NULL amounts.
- No billing dated before admission.

---

## Holes in the readmission definition

| Hole | What the data shows | Decision |
|---|---|---|
| Which encounters count? | 2,590 index stays have an inpatient readmission. Another 1,501 have only an ED return. | Inpatient → inpatient only. ED returns are a separate measure. |
| Planned readmissions | 719 of 2,590 readmissions (28%) follow a `planned_readmission` discharge. | Not counted. This is the only planned-care signal in the data, so it is a proxy. |
| Transfers | 330 readmissions start the same day as the discharge; 104 follow a `transferred` discharge. | A return on the discharge day is one continuous stay. |
| Deaths | 587 index stays end in `expired`. But 1,815 "dead" patients have later activity, and 39 expired index stays even show a readmission. | Drop them from the denominator, and flag the death flag as unreliable (finding 1). |
| Which specialty gets the blame? | The specialty differs in 70% of readmissions. | The discharging specialty. |
| Incomplete last 30 days | 1,145 index stays have less than a full window. | Excluded from the denominator. |
| Duplicate patients | 26 readmissions can only be seen through a duplicate patient ID. | Match on `person_key`. |
| Other hospitals | Not in the data. | Disclose: the rate is a lower bound. |

**Effect of the decisions, cumulative** (from `dq/checks/18_rh_definition_waterfall.sql`):

| Step | Readmitted / index stays | Rate |
|---|---:|---:|
| S0 naive: all closed inpatient stays | 2,590 / 29,020 | 8.92% |
| S1 drop deaths | 2,551 / 28,433 | 8.97% |
| S2 drop the last 30 days | 2,504 / 27,309 | 9.17% |
| S3 planned readmissions not counted | 1,787 / 27,309 | 6.54% |
| S4 same-day returns = one stay | 1,519 / 27,309 | 5.56% |
| **S5 match through duplicate patient IDs** | **1,542 / 27,309** | **5.65%** |

**The definition alone moves the headline rate from 8.92% to 5.65%**, a 37% relative drop. That is bigger than any cleaning fix, so leadership needs to sign off the definition before the number is published.
