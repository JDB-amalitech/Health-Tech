# Step 5: Prove it's safe

Each claim has a saved proof in [evidence/](../evidence/).

| Claim | How we proved it | Result | Proof file |
|---|---|---|---|
| **The clinical system was never changed** | Took a snapshot of its structure and exact row counts before any work and after all of it, at both sizes | Identical | [evidence/source_untouched/](../evidence/source_untouched/) |
| **The nightly job can't change it** | Tried to delete and create things in `clinical` using the job's account | `permission denied` every time | [evidence/refresh_proofs/access_test.txt](../evidence/refresh_proofs/access_test.txt) |
| **Dashboard users only see the dashboard** | Opened all four dashboard views, then tried the clinical tables, the working areas, and deleting from a view | Views open; everything else is refused | [evidence/refresh_proofs/access_test.txt](../evidence/refresh_proofs/access_test.txt) |
| **Running the refresh twice gives the same result** | Ran it twice in a row and compared row counts in all 25 tables | Identical | [evidence/refresh_proofs/refresh_twice_HealthCare.txt](../evidence/refresh_proofs/refresh_twice_HealthCare.txt) |
| **Two refreshes can't run at once** | Started a second refresh while one was running | The second stopped: "another refresh holds the lock" | [evidence/refresh_proofs/advisory_lock_test.txt](../evidence/refresh_proofs/advisory_lock_test.txt) |
| **A provider move is recorded** | Moved provider 3001 to department 205 inside a test, then undid it | Old period closed 2026-12-01, new period opened 2026-12-02 | [evidence/refresh_proofs/scd2_demo_HealthCare.txt](../evidence/refresh_proofs/scd2_demo_HealthCare.txt) |
| **No visit or money is lost** | Nightly check [dq/checks/20_reporting_integrity.sql](../dq/checks/20_reporting_integrity.sql) | Every visit links to its lookups; revenue matches the cleaned source to the cent | [evidence/dq/](../evidence/dq/) |

The provider test can be re-run at any time without changing anything:

```
python scripts/refresh.py --db HealthCare --demo-scd2 3001 205
```
