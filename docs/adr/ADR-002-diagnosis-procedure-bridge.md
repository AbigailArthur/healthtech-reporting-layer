# ADR-002: Bridge tables for the diagnosis-procedure relationship

**Status:** Accepted

## Context

Q2 asks which conditions and treatments go together. In the source, diagnoses
and procedures each belong to an encounter but not to each other: an encounter
with 3 diagnoses and 2 procedures has 6 possible pairs. Two data problems make a
direct join wrong:

- The same code is stored with and without its dot (`I50.9` and `I509`; F12),
  so one condition looks like two.
- 2,100 times an encounter lists the same diagnosis twice (F13), so joining rows counts
  that pair twice for the same visit.

## Decision

Two bridge tables, each with **one row per encounter per normalised code**:

- `bridge_encounter_diagnosis (encounter_id, icd10_code)`, dots removed,
  primary key on both columns so a repeat cannot be stored.
- `bridge_encounter_procedure (encounter_id, cpt_code)`, same rule.

A pair is counted once per encounter that has both codes. The counts are
pre-computed into `agg_diagnosis_procedure_pair` (ADR-003). Code descriptions
live once each in `dim_diagnosis_code` and `dim_procedure_code`; a check
constraint prevents a dotted code from entering.

## Alternatives considered

- **Join `diagnoses` to `procedures` directly.** Rejected: repeated rows multiply
  the count, and the two code formats split it.
- **Use only the primary diagnosis.** Rejected as the default: 2,806 encounters
  have no diagnosis and 1,515 have more than one primary (F13), so "the primary
  diagnosis" is not well defined in this data. It remains possible from the bridge
  if leadership wants it.
- **Store codes in arrays on the fact table.** Rejected: harder to join, count and
  constrain than ordinary rows.

## Consequences

- The answer counts encounters, which is what "go together" means to a clinician.
- All 300 recorded pairs are available, not only the top 20.
- A pair shows co-occurrence, not cause: some frequent pairs are clinically
  implausible (see the Q2 answer in `docs/findings.md`), which the client memo
  states.
