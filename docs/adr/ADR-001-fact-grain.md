# ADR-001: One row per clinical encounter in the central fact table

**Status:** Accepted

## Context

All four questions are built from encounters: Q1 counts them, Q2 pairs their
diagnoses and procedures, Q3 links each one to the patient's next stay, and Q4
attaches their bills. The source data is messy (findings F2, F7, F10, F13): some
encounters point to missing patients or providers, some have impossible dates,
some have no diagnosis or bill.

## Decision

`reporting.fact_encounter` holds **exactly one row per encounter in
`clinical.encounters`, and every encounter is kept**. Problem rows are flagged,
not dropped: `patient_missing`, `provider_missing`, `discharge_before_admission`,
plus the readmission flags (`literal_index`, `literal_readmitted`, `refined_index`,
`refined_readmitted`) and the department with its source (`department_source`).

Bills have their own fact, `fact_bill`, at one row per bill after exact
duplicates are removed, because an encounter can have more than one bill.

## Alternatives considered

- **One row per diagnosis or per bill.** Rejected: an encounter would appear
  several times, so encounter counts would need `DISTINCT` everywhere and would be
  easy to double-count.
- **One row per patient.** Rejected: readmissions need the order and dates of
  individual visits.
- **Drop bad encounters during the refresh.** Rejected: totals would no longer
  reconcile with the clinical system, and the decision about what is "bad" would
  be hidden inside the load.

## Consequences

- `count(*)` on the fact always equals the clinical encounter count;
  `reporting.refresh_log` records both on every run, so anyone can check.
- Each report decides explicitly which flagged rows to exclude (the refined
  readmission definition excludes impossible dates, for example).
- The fact is the base for questions not yet asked; the four summary tables
  (ADR-003) are built from it.
