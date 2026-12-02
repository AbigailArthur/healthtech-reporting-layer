# Memo: should any of this move to a NoSQL store?

**To:** Dr. Efua Mensah, Director of Clinical Informatics

**Re:** The proposal to move reporting to MongoDB

## Short answer

Not this year, and not for the four leadership questions. The questions are
relational by nature, the data problems we found are the kind a stricter database
prevents and a looser one hides, and the volume is small for a single PostgreSQL
server. A few future workloads would suit a document or key-value store; for
each, PostgreSQL can serve them today without a new product.

## What decides the choice

A document store (MongoDB) keeps each record as a self-contained document and is
strongest when an application reads or writes one whole object by its key, when
the shape of records varies, or when writes must spread across many servers. A
key-value store (Redis) is strongest at fetching a small value by key very fast.
A relational database is strongest when questions combine many kinds of record,
when totals must add up exactly, and when rules about the data must always hold.

## Workloads that stay relational

| Workload | Why relational |
|---|---|
| Q1 Specialty volume | Counts and distinct patients across encounters, specialties and months: grouping and joining, which SQL does natively. |
| Q2 Conditions and treatments | A many-to-many relationship between diagnoses and procedures through encounters (ADR-002). In a document store, either each encounter document embeds both lists and every pair count scans all documents, or the lists live apart and must be joined, which document stores do poorly. |
| Q3 Readmissions | Orders each patient's visits in time and compares one visit with the next. SQL window functions do this in one query; a document store would need application code or a complex pipeline. |
| Q4 Revenue | Money must reconcile exactly. Relational constraints and transactions guarantee that a refresh is all or nothing (ADR-005). |
| Provider department history | Date ranges with a rule that each provider has one current department, enforced by the database (ADR-004). |
| Data quality | 646 records point to rows that do not exist and 420 bills were entered twice (findings F4, F7). Those happened because the clinical schema has no foreign keys or constraints. The reporting layer adds them. A schemaless store would make this class of error easier, not harder. |

## Workloads that would suit a document or key-value store

| Workload | Suits | Why | What to do this year |
|---|---|---|---|
| A patient or clinician app showing "this encounter" (diagnoses, procedures and bills together) | Document | One read of one whole object by its id, no aggregation | Store a JSON document per encounter in a PostgreSQL `jsonb` column if the app arrives |
| Specialty-specific assessment forms whose fields differ by department | Document | Record shape varies and changes often | `jsonb` column alongside the fixed columns |
| Device readings or other high-volume streams | Document or time-series | Many small writes, read back by device and time | Not a current need; revisit if it arrives |
| Caching dashboard results or user sessions | Key-value | Very fast lookup of a small value by key | Not needed: the summary tables already answer in 2-16 ms |

## Why not move now

- **The questions do not fit the model.** All four combine several kinds of record;
  the reporting layer answers them in milliseconds on PostgreSQL.
- **Volume is small.** The supplied extract is about 0.4 GB; three times next
  year's volume is estimated at about 5 GB. One server handles this comfortably,
  so the main reason for a document store, spreading data across servers, does
  not apply.
- **No new products this year.** A second database means new skills, backups,
  security reviews and monitoring, for no measured benefit.
- **It would hide the data problems.** The value of this work is making the data
  trustworthy; constraints are part of how.

## Recommendation

Keep reporting on PostgreSQL. If a workload from the second table arrives, start
with PostgreSQL's `jsonb` type, which stores and indexes documents in the same
database. Revisit a dedicated document or key-value store only if a workload
needs to spread writes across several servers or the team outgrows one server,
neither of which the evidence suggests.

On the other proposal, adding indexes to the clinical database: it is ruled out
by the decision that the clinical database is never touched, and it would not help
these questions anyway, because they aggregate every row rather than look up a
few (`docs/findings.md`, section 1).
