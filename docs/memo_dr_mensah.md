# Memo: reporting layer for leadership reports

**To:** Dr. Efua Mensah, Director of Clinical Informatics

**From:** Abigail Arthur, Data Engineering

**Date:** 2 December 2026

## What you asked for, and what you now have

| You asked for | Delivered |
|---|---|
| The four questions answered fast enough to pull up mid-meeting | Each now answers in under 0.02 seconds, down from 2-5 seconds, and stays that fast at three times next year's volume. |
| The clinical database never touched | Reports read a separate copy, rebuilt once a night by an account that cannot change clinical data. |
| A documented schedule, a diagram, not a black box | Nightly at 02:00, about one minute; a one-page diagram; plain, readable steps; a log of every run. |
| Provider department history tracked from now on | Done. For the past: 59% of visits have it on record, 37% can be reliably inferred, 4% is lost. |
| Holes in the readmission definition | Found and measured (below). |

Every answer has been checked against the clinical system row by row, at today's volume and at three times next year's.

## What we found

1. **The readmission definition counts the wrong things.** It counts follow-up appointments, planned returns and patients who died. It gives about 24% and names Oncology the worst department. A standard definition gives 5-7% and names Oncology the best.
2. **1,812 patients recorded as having died have later visits.** Either the death records or the patient records are wrong.
3. **Revenue is overstated** by 872,820.60 through 420 bills entered twice; another 636,177.56 is billed to visits that do not exist.
4. **About 240 patients appear to have two records**, so some readmissions are missed.
5. **No department was recorded on any visit before July 2025.**

## What I recommend

1. **Agree the readmission definition** with whoever administers the penalty, before the new fiscal year.
2. **Ask medical records to review** the deceased patients with later visits and the duplicate patients.
3. **Ask finance to confirm** the duplicate bills, 141 negative charges, and which payment field is correct.
4. **Check the trust scorecard before each meeting.** One query shows whether last night's numbers are current and reconcile. A refresh that fails its checks is rolled back automatically, so a bad night never replaces good data.
5. **Stay on PostgreSQL.** Moving to MongoDB or adding indexes to the clinical database would not help these questions.

## What I could not verify

- Whether the duplicate bills and negative charges are errors or genuine charges and refunds.
- Which is wrong for the 1,812 patients: the death record or the patient's identity.
- Whether 2,806 visits with no diagnosis and no bill were cancellations.
- Where 29 doctors who work in two departments were before July 2025.
- Speeds on your servers: timings were measured on modest test hardware with the data copied to simulate growth.

Full detail: `docs/findings.md`. Design decisions: `docs/adr/`.
