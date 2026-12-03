# Step 3: Design

## The two diagrams (open in draw.io)

| File | Shows |
|---|---|
| [3_design_source_erd.drawio](3_design_source_erd.drawio) | The clinical system as delivered. Red dashed lines are links the data implies but the database **does not enforce**. |
| [3_design_reporting_erd.drawio](3_design_reporting_erd.drawio) | The new reporting layer, from the tables to the four dashboard views. |

**To open:** go to [app.diagrams.net](https://app.diagrams.net) (or the draw.io desktop app), then **File → Open from → Device**, and pick the file. Both diagrams were generated from the live database, so every table and column name matches what was built.

## What is wrong with the source design

The clinical system has 8 tables. Only the ID columns are protected. Nothing else is:

| Missing rule | What it let into the data |
|---|---|
| Links between tables (foreign keys) | 95 visits with no patient, 240 with no provider, 311 bills for visits that don't exist |
| "No duplicates" rules | 420 duplicate bills, 252 duplicate visits, 2,100 duplicate diagnoses |
| Allowed values | sex written 10 different ways; payment status contradicting the amounts on 72,717 bills |
| Date sense checks | 180 visits discharged before they were admitted; 28 birth dates in the future |
| History | a provider's department is overwritten when they move, so the past is lost |

## The new design in plain words

Picture a list of every hospital visit in the middle, with small lookup lists around it:

```
                 patients   providers (with history)   dates
                        \          |                  /
   specialties ----  ONE ROW PER VISIT (fact_encounter)  ---- departments
                        /          |                  \
            diagnoses per visit   procedures per visit   visit type
                                   |
          four answers worked out every night  →  the DASHBOARD people open
```

| Part | What it is | Why |
|---|---|---|
| `fact_encounter` | One row per visit, after removing duplicates. The bill totals sit on the same row. | Q1, Q3 and Q4 all count visits. 97.7% of visits have exactly one bill, so the money belongs on the visit. |
| Lookup tables (`dim_…`) | Patients, providers, specialties, departments, dates, visit types, diagnoses, procedures, each with readable names | Reports show names, not ID numbers |
| Per-visit lists (`bridge_…`, `fact_encounter_dx_px`) | A visit's diagnoses, its procedures, and every diagnosis–procedure pair | Q2. Kept apart from the money so revenue can't be double-counted. |
| `dim_provider` with history | One row per provider **per period** in a department | Reports about the past show where the provider was at the time |
| Pre-computed answers (`fact_readmission`, `mv_…`) | The four answers, recalculated every night | Answers in milliseconds |
| `dashboard` | Four read-only views, one per question | What people actually open |

Every lookup table has an "Unknown" row, so a visit with a missing patient or provider still counts in the totals instead of disappearing.

## Provider department history: how much can be recovered

**Partially recoverable.**

- **From July 2025: high confidence.** Departments are recorded on visits from then on. 29 of 318 providers moved, and one move date per provider explains 98.5% of their visits.
- **The exact day of a move: medium confidence.** It could be a few days off.
- **Before July 2025: lost.** Nothing in the data records it. We assume each provider was in their earliest known department and label those rows "assumed".
- **From now on: nothing is lost.** The nightly refresh compares every provider's department with yesterday's and records any move.

The reasoning behind each choice is in [8_decision_notes.md](8_decision_notes.md).
