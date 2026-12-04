# Step 7: Test the alternatives

The team had two other ideas: **add indexes to the clinical system**, or **move to MongoDB**. We tested both instead of guessing.

## Idea 1: "Just add indexes to the clinical system"

An index is like the index at the back of a book: it helps find a few specific rows quickly.

**How we tested it safely:** on a throwaway copy (`clinical_1x_idx`), never the real system. Every test script refuses to run on any other database. We added the 9 indexes this camp proposed ([experiments/02_index_camp.sql](../experiments/02_index_camp.sql)).

**Reading (typical time):**

| Question | No indexes | With indexes | Dashboard |
|---|---:|---:|---:|
| Q1 Readmissions | 0.63 s | 0.88 s | 0.15 s |
| Q2 Conditions and treatments | 4.12 s | 5.64 s | 0.21 s |
| Q3 Activity | 3.71 s | 5.44 s | 0.004 s |
| Q4 Revenue | 1.10 s | 1.51 s | 0.005 s |
| One patient's history | 0.16 s | **0.03 s** | n/a |

None of the four questions got faster. They read whole tables, and an index only helps when you want a few rows. Looking up one patient did get about 5× faster.

**Writing, the bedside work** ([experiments/01_insert_cost.sql](../experiments/01_insert_cost.sql), undone afterwards):

| Adding | No indexes | With indexes | Slower by |
|---|---:|---:|---:|
| 100,000 visits | 0.48 s | 2.10 s | 4.4× |
| 100,000 diagnoses | 0.46 s | 1.21 s | 2.6× |
| 100,000 bills | 0.43 s | 0.62 s | 1.5× |
| 5,000 visits, one at a time | 32 ms | 77 ms | 2.4× |

The indexes also add 203 MB, a third more storage.

**Verdict: no.** The four questions are no faster, recording care gets slower, and the brief says not to touch the clinical system anyway. Indexes inside the reporting layer are fine, because they never slow the bedside.

## Idea 2: "Move everything to MongoDB"

MongoDB stores each record as one self-contained document, for example a patient with all their visits inside. We didn't install it (no new products this year). PostgreSQL can store the same documents (JSONB), so we built the MongoDB-style model there, on 1.4 million visits ([experiments/03_patient_timeline_jsonb.sql](../experiments/03_patient_timeline_jsonb.sql)).

| Task | Document (MongoDB-style) | Tables (our design) | Better |
|---|---:|---:|---|
| Show one patient's whole history | **0.5 ms** | 5 ms | Document, but both are instant |
| Top diagnosis–procedure pairs, all patients | 3.6 s | **0.15 s** | Tables, 24× |
| Monthly revenue by specialty | 3.3 s | **0.005 s** | Tables, about 600× |
| Readmissions (compare a patient's stays over time) | must open every patient's document | one pre-computed table | Tables |
| Record one payment | must update the money in **two** documents | one row | Tables |

## Which jobs suit a document store, and which stay in tables

| Suits a document or key-value store | Stays in tables |
|---|---|
| Showing **one** patient's or one visit's full record | Anything across **many** patients: totals by month and specialty |
| Caching ready-made dashboard numbers (key → number) | Many-to-many links, like diagnoses ↔ procedures |
| | Comparing a patient's visits over time (readmissions) |
| | **Money**: a payment must be recorded once, everywhere, at the same moment |

All four leadership questions are in the right-hand column.

**Verdict: no MongoDB.** If a single-patient timeline screen is ever needed, PostgreSQL can serve it as a document view, using the shape already tested here, with no second database to buy, run and keep in sync.

To repeat a test (throwaway copy only): `bash experiments/run.sh clinical_1x_idx experiments/02_index_camp.sql`.
