# Memo: the new reporting layer

**To:** Dr. Efua Mensah, Director of Clinical Informatics
**Date:** 3 December 2026

## In short

The four leadership questions now answer in **under half a second**, even at about eight times today's volume. On the clinical system they took **up to 17.4 seconds**. The clinical system is never changed: the reporting layer can only read it, and we proved it. Before the readmission rate goes to the board, **we need three decisions from you**.

## Against your success criteria

| You asked for | Result |
|---|---|
| Answers fast enough to pull up mid-meeting | **Met.** All four questions in under 0.5 s at both test sizes, even first thing in the morning. |
| Still fast at next year's growth | **Met.** Tested at about 3× and 8× today's volume. |
| Clinical database never touched | **Met.** Read-only access, and identical before-and-after snapshots. |
| Provider department history | **Built.** Every move is recorded nightly from now on. The past is partly recoverable (below). |
| A documented refresh schedule | **Met.** Nightly at 02:00, safe to run twice, with a log of every run. |
| Understandable, not a black box | **Met.** Two diagrams, plain numbered SQL files, six short decision notes. No stored procedures. |

| Question | Clinical system | New dashboard |
|---|---:|---:|
| Which specialties keep readmitting patients | 1.7 s | **0.17 s** |
| Which conditions and treatments go together | 17.4 s | **0.16 s** |
| How busy each specialty is, month by month | 16.2 s | **0.002 s** |
| Where the money comes from | 4.4 s | **0.004 s** |

Typical times at the larger test size (about 4.2 million visits).

## What the data told us

The extract is not "fine": we found 26 problems. The most important:
1. **The "patient died" flag can't be trusted.** 9,404 visits are dated after the recorded death.
2. **Payment status is wrong on half of all bills.** We calculate revenue from the amounts instead.
3. **Revenue now matches to the cent.** 870,000 of duplicate bills removed. 636,000 of bills for visits that don't exist are shown separately.
4. **Departments were only recorded from July 2025.**
5. **Provider moves were never stored.** From July 2025 we rebuilt them with high confidence. Before that, they are lost.

## Decisions we need from you

1. **The readmission definition.** Your definition has holes. Filling them moves the rate from **8.9% to 5.65%**. We recommend: inpatient returns only; planned readmissions and same-day transfers not counted; the latest 30 days left out until complete; duplicate patient records treated as one person.
2. **Which specialty is held responsible.** We recommend the one that discharged the patient. In 70% of readmissions it isn't the one that readmitted them.
3. **Patient counts by quarter or year.** Monthly counts can't be added up, so these would be built as separate figures.

## What we could not verify

- **Readmissions to other hospitals** aren't in the data, so the true rate is probably higher than ours.
- **Planned readmissions** are recognised only from the discharge label.
- **What "expired" and the sex codes 1, 2 and U really mean.** There is no code book, so we flagged rather than guessed.
- **Speed on your production server.** We tested on a laptop with default settings, using scaled-up copies of the extract.
- **That 02:00 is quiet** on the clinical system. The refresh takes about 15 minutes at the larger size.

## Recommendation

Agree the readmission definition, then switch on the nightly refresh. Don't add indexes to the clinical database: it slowed recording care by up to 4.4× and didn't speed up the questions. Don't add MongoDB: it was 24 to 600 times slower for these questions.

## One improvement beyond the brief: a read-only dashboard for your analysts

Your analysts are blocked during business hours because their reports slow the clinical system. They can now open the four answers at any time, in pgAdmin, DBeaver or Excel. They use a read-only account that **cannot reach the clinical system at all**, and every answer is pre-computed, so there is no load on patient care. The rules (no duplicate bills, no double-counted money) are built in, so the numbers no longer depend on one analyst knowing the SQL. Giving a person access is one line for the database administrator.
