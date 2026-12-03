# Step 8: Decision notes (ADRs)

Six short notes. Each one says what was decided, why, and what it means. All accepted on 2 December 2026.

---

## ADR-1: What one row of the central table means

**Decision.** The central table, `fact_encounter`, has **exactly one row per hospital visit**, after duplicates are removed.

**Why.** Q1 (readmissions) and Q3 (activity) count visits. Q2 (conditions and treatments) and Q4 (money) hang off a visit. Billing turned out to be one bill per visit: 97.7% of visits have exactly one bill, and of the 419 with two, 418 were exact copies. So the bill totals sit on the visit row instead of in a separate table.

**Means.** Revenue is read from this one table, so it can't be double-counted. The 311 bills for visits that don't exist are kept separately and shown as "unattributed", so totals still match finance.

## ADR-2: Where the reporting layer lives

**Decision.** In **separate areas (schemas) of the same PostgreSQL database**: `staging`, `reporting`, `dq` and `dashboard`. The nightly job's account can only **read** the clinical tables.

**Why.** No new products are allowed this year. "Never touch the clinical system" is then enforced by the database itself, not by promise, and it is easy to prove (step 5).

**Means.** The nightly refresh shares the server with the clinical system, so it runs at 02:00. **For production** we recommend a read-only copy (replica) of the clinical database, with the reporting layer on that copy. The bedside system then never feels the load.

## ADR-3: What was pre-computed

**Decision.** The four answers are **worked out every night and stored**, one per question: `fact_readmission`, `mv_dx_px_pairs`, `mv_monthly_volume`, `mv_monthly_revenue`. The dashboard views read from these.

**Why.** The data changes once a day, so there is no reason to recalculate the same answer every time someone asks. Stored answers come back in milliseconds.

**Means.**
- Answers are as fresh as last night's refresh.
- **Distinct patients can't be added up across months,** because one person can visit in several months. They are stored per month, as asked. A quarterly or yearly count would need its own figure.
- The refresh swaps in the new answers without blocking anyone reading the old ones.

## ADR-4: The diagnosis–procedure many-to-many

**Decision.** A visit can have several diagnoses and several procedures. They are kept in **two separate per-visit lists**, plus a pre-built list of every diagnosis–procedure pair per visit (`fact_encounter_dx_px`).

**Why.** Joining both lists to the visit at once multiplies the rows. Done on the source, it reports revenue of 465.6 million against a true 265.3 million (1.76×).

**Means.** Rule: **never add up money across these lists.** Q2 only counts pairs. Money is read only from the visit table (ADR-1).

## ADR-5: Tracking provider department history

**Decision.** `dim_provider` keeps **one row per provider per period**, with a start and end date. Each visit links to the row that was valid on its admission date.

**Why.** Compliance requires reports about the past to show where a provider was at the time. The clinical system only keeps today's department.

**How much is recoverable: partially.**

| Period | Confidence | Why |
|---|---|---|
| From 2025-07-01 | High | Departments are recorded on visits. 29 of 318 providers moved; one move date explains 98.5% of their visits. |
| The exact move day | Medium | Could be a few days off |
| Before 2025-07-01 | None | Not in the data. Assumed, and labelled "assumed". |
| From now on | Complete | The nightly refresh records every move |

## ADR-6: No indexes on the clinical system, no MongoDB

**Decision.** Don't add indexes to the clinical system, and don't add MongoDB.

**Why** (tested, step 7):
- **Indexes** didn't make any of the four questions faster, and made recording care 1.5–4.4× slower.
- **MongoDB-style documents** were 24 to 600 times slower for the four questions. They are only better for showing one patient's record, and PostgreSQL can already do that.

**Means.** PostgreSQL stays the only system. Indexes inside the reporting layer are fine, because they never slow the bedside.
