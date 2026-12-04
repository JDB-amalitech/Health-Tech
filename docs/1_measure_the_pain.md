# Step 1: Measure the pain

**We asked the four questions directly on the clinical system. 7 of 8 timings miss the 1-second target, and the slowest takes 17.4 seconds.**

## The target

**Under 1 second per question,** so an answer can be pulled up mid-meeting. That applies even to the first run of the day.

## The test data

The sample data is small, so we grew it with the provided `scripts/scale_up.py`. The hospital's own `schema.sql` and `load.sql` were used **unchanged**.

| Copy | Visits | Patients | Size | Compared with today |
|---|---:|---:|---:|---|
| `clinical_1x` (script default) | 1.4 million | 405,200 | 780 MB | about 3× today's volume |
| `clinical_3x` (3× that) | 4.2 million | 1.2 million | 2.3 GB | about 8× today: growth for years to come |

## Results on the clinical system

Each question was written as plain SQL straight on the `clinical` tables, the way an analyst would ask it today (the "baseline").

| Question | 1× first run | 1× typical | 3× first run | 3× typical |
|---|---:|---:|---:|---:|
| Q1 Which specialties keep readmitting patients | 0.85 s | 0.63 s | 1.92 s | 1.73 s |
| Q2 Which conditions and treatments go together | 6.33 s | 4.12 s | 14.85 s | 17.44 s |
| Q3 How busy each specialty is, month by month | 3.87 s | 3.71 s | 17.15 s | 16.16 s |
| Q4 Where the money comes from | 1.15 s | 1.10 s | 4.92 s | 4.37 s |

Only Q1 at 1×, once warmed up, meets the target.

**Why Q2 at 3× is slower "typical" (17.44 s) than "first run" (14.85 s).** At 3× the tables are far bigger than PostgreSQL's default 128 MB memory cache (`shared_buffers`). So even a "warm" run cannot keep them in memory: the saved query plans show the warm run of Q2 still reads 126,688 of its 128,410 blocks from outside that cache, almost as many as the cold run (128,224). At this size, warm and cold do the same work, and the difference is ordinary run-to-run noise on a laptop: the six warm runs ranged from 13.7 s to 18.1 s, and an earlier full measurement of the same query gave 13.6 s cold and 13.6 s warm. Both numbers are kept as measured. Either way Q2 is 14 to 18 times over the 1-second target.

## Why it is slow

The clinical system is built to record one visit at a time. To answer a monthly question it has to read whole tables and match them up, every single time:
- Q1 matches every visit against every other visit by the same patient, to find returns within 30 days.
- Q2 matches visits to diagnoses and to procedures, which multiplies the rows.
- Q3 counts distinct patients across every visit.
- Q4 has to remove duplicate bills before adding up.

The bigger the data, the slower it gets, and all that reading competes with doctors and nurses using the same system.

## How we timed it

[measure/measure.py](../measure/measure.py) follows the program's measurement template:
1. **First run of the day ("cold"):** stop the database, clear the computer's memory cache, start the database, run the question once.
2. **Typical ("warm"):** run once and discard, then run 6 times and take the middle value (median).

Every result is saved in [measure/results.csv](../measure/results.csv). Each row also records the cold-cache method and the two memory settings in force (`shared_buffers` 128 MB, `work_mem` 4 MB, both PostgreSQL defaults).

## The test machine, and repeating this elsewhere

| | |
|---|---|
| Database | PostgreSQL 16.16, Docker image pinned in [docker-compose.yml](../docker-compose.yml), default settings |
| Container | Docker Desktop on WSL2; `shm_size: 1g` (a container limit, not a PostgreSQL setting) |
| Machine | Windows 11 laptop, 8 CPUs, 15.5 GB memory |
| Driver | psycopg 3.3.9 ([requirements.txt](../requirements.txt)) |

Absolute times depend on the hardware: a faster server will be faster for **both** the clinical system and the dashboard. What carries over is the comparison, because before and after were measured on the same machine, the same data and the same method. To repeat it on other hardware, run `measure/measure.py` for both the baseline and the dashboard on that machine and compare those two, not against the numbers above.
