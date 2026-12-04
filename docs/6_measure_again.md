# Step 6: Measure again

**Every question now answers in under half a second, at both sizes, even on the first run of the day.** Before, on the clinical system, they took up to 17.4 seconds.

Built by `measure/report.py` from every timing saved in `measure/results.csv`. Target: under 1 second.

## The four questions: clinical system (source) vs dashboard (layer)

Cold = first run of the day (empty memory). Warm = typical time once the data is in memory.

| Question | 1× source cold | 1× source warm | 1× layer cold | 1× layer warm | 3× source cold | 3× source warm | 3× layer cold | 3× layer warm |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| q1_readmission_30d | 854 ms | 625 ms | 218 ms | 152 ms | 1.92 s | 1.73 s | 156 ms | 170 ms |
| q2_dx_px_pairs | 6.33 s | 4.12 s | 424 ms | 215 ms | 14.85 s | 17.44 s | 177 ms | 158 ms |
| q3_monthly_activity | 3.87 s | 3.71 s | 22 ms | 4.0 ms | 17.15 s | 16.16 s | 18 ms | 2.4 ms |
| q4_monthly_revenue | 1.15 s | 1.10 s | 25 ms | 5.4 ms | 4.92 s | 4.37 s | 21 ms | 3.7 ms |

## How long the nightly refresh takes

| Step | 1× | 3× |
|---|---:|---:|
| 01_staging | 54.2 s | 156.9 s |
| 02_dims | 5.3 s | 19.8 s |
| 03_facts | 102.4 s | 403.4 s |
| 04_aggregates | 0.0 s | 0.0 s |
| 05_refresh | 8.3 s | 27.6 s |
| dq_checks | 99.5 s | 295.7 s |
| **total** | **270 s** | **903 s** |
