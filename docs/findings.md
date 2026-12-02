# Diagnosis: the clinical schema as-is

This document is deliverable 1. It answers the four leadership questions directly
against the clinical schema, reports how long that takes, and lists every data
problem found, ranked by business risk.

All counts are from the supplied extract (138,688 encounters) unless stated.
Every finding cites the profiling check that produced it (`P01`-`P20` in
`sql/profiling/profile_clinical.sql`; output in `docs/evidence/profiling_results.txt`).

## Summary

- **None of the four questions can be answered "instantly" from the clinical schema.**
  At next year's scale each takes 1.9-3.5 s, and 3.1-5.0 s at three times that.
  Indexes would not fix this; the time goes into aggregating every row.
- **The readmission definition as written overstates the rate about fourfold and
  ranks the specialties wrongly.** It would point the penalty response at Oncology,
  which on a corrected definition has the lowest rate.
- **1,812 patients recorded as having died have 9,400 later visits.** Either the
  "expired" code or patient identity is unreliable.
- **Revenue is overstated by 872,820.60** through 420 bills entered twice, and
  636,177.56 more is billed to encounters that do not exist.
- **Department was not recorded on any encounter before 1 July 2025**, so provider
  department history for that period can only be partly reconstructed.

## 1. The four questions, answered against the clinical schema

The baseline queries are in `sql/baseline/`. They apply the minimum cleaning needed
for a correct answer (normalising diagnosis codes, removing duplicate bills), so the
timings are for a correct answer, not a naive one.

### How timings were measured

`scripts/benchmark.ps1`, on PostgreSQL 16.16 with default settings, capped at
2 CPUs and 2 GB to model modest hardware. For each query: one **cold** run
(database stopped, operating-system file cache dropped, database restarted), then
five **warm** runs, reporting the median. Every run is in `benchmarks/results.csv`.

Factor 4 (554,752 encounters) matches the brief's "about half a million"; factor 12
is three times that.

| Question | Factor 4 cold | Factor 4 warm median | Factor 12 cold | Factor 12 warm median |
|---|---:|---:|---:|---:|
| Q1 Specialty volume | 3,209 ms | 3,450 ms | 5,476 ms | 4,995 ms |
| Q2 Diagnosis-procedure pairs | 3,401 ms | 2,839 ms | 4,490 ms | 4,264 ms |
| Q3 Readmission rate | 2,531 ms | 2,221 ms | 4,629 ms | 3,907 ms |
| Q4 Revenue | 2,532 ms | 1,860 ms | 3,021 ms | 3,065 ms |

**Why it is slow.** Cold and warm times are almost equal, so the time is not spent
reading from disk; it is spent grouping, counting distinct patients and sorting
hundreds of thousands of rows with 4 MB of sort memory. An index helps find a few
rows; these questions must aggregate all of them. Every run also re-reads the
clinical tables, which is the load that slows bedside systems.

### The answers

Full results: `docs/evidence/answers/` (one CSV per question).

**Q1 - How busy is each specialty?** 864 rows: 12 specialties x 3 visit types x 24
months (September 2024 - August 2026). Over the two years General Medicine is
busiest (16,293 encounters, 11,622 patients) and General Surgery least busy (7,512
encounters). Outpatient visits are 58% of all encounters.

**Q2 - What conditions and treatments go together?** The strongest pair by far is
breast cancer (C50.911) with chemotherapy infusion (CPT 96413): 1,619 encounters.
The next pairs, at 820-900 encounters each, are common chronic conditions with a
routine office visit. Some frequent pairs are not clinically plausible (heart
failure with hip replacement), so pairs show what was recorded together, not cause.

**Q3 - Which specialties keep readmitting patients?** Reported two ways:

| Specialty | Brief's definition | Refined definition |
|---|---:|---:|
| General Surgery | 24.7% | **7.2%** (highest) |
| Orthopaedics | 23.6% | 7.1% |
| Cardiology | 24.3% | 6.8% |
| ... | 23.4-24.3% | 5.8-6.7% |
| Oncology | **27.1%** (highest) | **5.0%** (lowest) |

See finding F1 for why the two differ.

**Q4 - Where does the money come from?** 263.8 million billed and 183.0 million paid
(69.4%) after removing duplicate and unattributable bills. General Medicine (11.9%)
and Oncology (11.1%) lead; General Surgery is smallest (5.5%). Inpatient stays
produce 77.5% of billed revenue from 21% of encounters.

## 2. Findings, ranked by risk

**Risk levels.** *Critical*: could change a leadership decision or the penalty
response. *High*: materially misstates a reported figure. *Medium*: distorts a
subset of figures or edge cases. *Low*: does not affect the four questions today.

| Rank | Finding | Evidence | Size | Risk |
|---|---|---|---|---|
| F1 | Readmission definition counts follow-ups, deaths, planned returns | P18 | 33,463 "readmissions", 19,739 of them outpatient | Critical |
| F2 | Patients recorded as died have later visits | P16 | 1,812 patients, 9,400 visits | Critical |
| F3 | Probable duplicate patient records | P15 | 240 groups, 481 records | High |
| F4 | Bills entered twice | P03 | 420 bills, 872,820.60 | High |
| F5 | No department on encounters before July 2025 | P06 | 57,434 encounters (41%) | High |
| F6 | Providers working in, or moving between, two departments | P17 | 37 providers; 3,649 encounters differ from current department | High |
| F7 | Records pointing to patients, providers or encounters that do not exist | P01 | 311 bills, 95 + 240 encounters | Medium |
| F8 | Negative charges and overpayments | P04 | 141 negative (-297,981.30); 436 overpaid | Medium |
| F9 | Payment status contradicts amount paid | P05 | e.g. 9,056 "paid" bills with nothing paid | Medium |
| F10 | Impossible or open encounter dates | P07, P10 | 565 never discharged; 180 discharged before admitted | Medium |
| F11 | Specialty disagrees between encounter, provider and department | P08 | 1,397 and 2,673 encounters | Medium |
| F12 | Diagnosis codes stored in two formats | P11 | 15,114 rows; 37 stored codes for 20 real ones | Medium |
| F13 | Encounters with no diagnosis and no bill; several primary diagnoses | P02, P12 | 2,806; 1,515 | Medium |
| F14 | Patient sex coded ten different ways | P13 | 10 codes; 3,372 blank | Low |
| F15 | Impossible patient birth dates | P14 | 1,645 born after registering; 139 visits before birth | Low |
| F16 | Patient age and sex inconsistent with specialty | P20 | 81% of Paediatrics encounters are adults | Low (unverified) |

### F1. The readmission definition overstates and misranks (Critical)

- **What.** "A discharge followed by a new encounter for the same patient within 30
  days" counts any next encounter. Of 33,463 such cases, 19,739 are outpatient
  visits, most likely planned follow-ups. It also counts planned returns (1,645),
  same-day transfers (94), stays whose 30-day window had not finished when the
  extract ended (5,611 discharges), and patients who died.
- **How detected.** P18 counts each hole separately; `sql/baseline/q3_readmission_rate.sql`
  computes both definitions per specialty.
- **Impact.** About 24% everywhere instead of 5-7%, and the ranking inverts: Oncology
  is worst on the brief's definition and best on the refined one. Patients on
  scheduled treatment come back often by design. Acting on the literal figure would
  target the wrong department ahead of the penalty.
- **Handling.** Both definitions are reported side by side. Refined: inpatient
  stays, discharged, not died / transferred / left against advice, discharged at
  least 30 days before the extract ends; readmitted if the next inpatient admission
  is within 30 days and the stay was not flagged as a planned readmission.
- **Action.** Confirm the definition with whoever administers the penalty; national
  schemes typically use a refined definition of this kind.

### F2. Patients recorded as died have later visits (Critical)

- **What.** 2,515 patients have an encounter discharged as `expired`; 1,812 of them
  have 9,400 encounters admitted after that date.
- **How detected.** P16.
- **Impact.** Either the discharge code is wrong or different people share a patient
  record. Mortality figures, readmission exclusions and patient counts are all
  affected, and the data cannot say which explanation is true.
- **Handling.** Not corrected. Died-at-discharge stays are excluded as readmission
  index stays, which is right whichever explanation holds.
- **Action.** A clinical records review of a sample of these patients.

### F3. Probable duplicate patient records (High)

- **What.** 240 groups (481 records) share first name, last name and date of birth;
  201 of the groups also share city and region.
- **How detected.** P15. With 56 first names, 50 last names and 22,908 birth dates,
  chance alone would produce about 13 such pairs, so most of the 240 are real
  duplicates.
- **Impact.** Distinct-patient counts are slightly overstated, and a readmission is
  missed when the return visit is under the other record.
- **Handling.** Not merged: merging patient records is a clinical-governance decision.
- **Action.** Review with the medical records team; consider a master patient index.

### F4. Bills entered twice (High)

- **What.** 420 encounters have two bills with identical amount and date.
- **How detected.** P03.
- **Impact.** Revenue overstated by 872,820.60.
- **Handling.** Identical bills counted once (`fact_bill`); each refresh logs how many
  were removed (`reporting.refresh_log`).
- **Action.** Finance to confirm these are double entries, not two genuine charges.

### F5. No department on encounters before 1 July 2025 (High)

- **What.** `encounters.department_id` is empty for every encounter admitted before
  1 July 2025 (57,434, 41%) and filled for every one after.
- **How detected.** P06; consistent with the schema comment about a system upgrade.
- **Impact.** Department-level reports before July 2025 cannot be built from the
  encounter itself, and compliance requires history of where each provider was.
- **Handling.** Each encounter carries a department and its source: `recorded`
  (81,254), `inferred_single_department` (52,042: the provider has only ever been
  seen in one department) or `unknown` (5,392). See the provider-history ADR.

### F6. Providers in two departments (High)

- **What.** Since July 2025, 3,649 encounters are recorded in a department other than
  the provider's current one. 37 providers appear in two departments: 10 show one
  clean move, 27 alternate back and forth, which looks like working at two
  hospitals rather than moving.
- **How detected.** P17.
- **Impact.** Reporting by a provider's *current* department misattributes past
  work, which is the compliance concern.
- **Handling.** Reports use the department recorded on the encounter. Department
  changes are now tracked over time in `reporting.provider_department_history`.

### F7. References to records that do not exist (Medium)

- **What.** 311 bills (636,177.56) belong to encounters not in the extract; 95
  encounters belong to patients not in it; 240 encounters to providers not in it.
- **How detected.** P01. The clinical schema has no foreign keys, so nothing stops this.
- **Impact.** Revenue cannot be attributed to a specialty; demographics are missing.
- **Handling.** Orphan bills are excluded from revenue and counted in `refresh_log`;
  orphan encounters are kept and flagged (`patient_missing`, `provider_missing`).

### F8. Negative charges and overpayments (Medium)

- **What.** 141 bills have negative charges (total -297,981.30); 139 of them are the
  only bill on their encounter, so they do not reverse an earlier charge. 436 bills
  record more paid than charged.
- **How detected.** P04.
- **Impact.** Revenue understated by up to 297,981.30 if these are sign errors.
- **Handling.** Kept as recorded: whether they are refunds or errors is a finance
  decision. **Action:** finance to review.

### F9. Payment status contradicts amount paid (Medium)

- **What.** The same pattern appears in every status: 9,056 `paid` bills show nothing
  paid; 9,004 `outstanding` bills show full payment.
- **How detected.** P05.
- **Impact.** Collections figures depend on which field is believed.
- **Handling.** Both billed and paid amounts are reported; status is not used.
  **Action:** finance to confirm which field is authoritative.

### F10. Impossible or open encounter dates (Medium)

- **What.** 565 encounters were never discharged (450 inpatient); 180 were discharged
  before they were admitted; 314 diagnoses and 159 procedures are dated after
  discharge.
- **How detected.** P07, P10.
- **Impact.** Length of stay and readmission windows are wrong for these stays.
- **Handling.** Excluded as refined readmission index stays; flagged
  (`discharge_before_admission`).

### F11. Specialty disagrees between columns (Medium)

- **What.** The encounter's specialty differs from its provider's specialty on 1,397
  encounters, and from its department's specialty on 2,673.
- **How detected.** P08.
- **Impact.** Up to 2% of encounters could be credited to a different specialty.
- **Handling.** The encounter's own specialty is used, as what the visit was booked
  as. Documented as a choice, not a certainty.

### F12. Diagnosis codes in two formats (Medium)

- **What.** 15,114 diagnosis rows store the code without its dot (`I509` instead of
  `I50.9`): 37 stored values for 20 real codes.
- **How detected.** P11.
- **Impact.** Without normalising, one condition is counted as two, and
  diagnosis-procedure pairs are split and undercounted.
- **Handling.** Dots removed before any grouping; `dim_diagnosis_code` holds one row
  per real code.

### F13. Missing and multiple diagnoses (Medium)

- **What.** 2,806 encounters have no diagnosis *and* no bill (the same encounters).
  1,515 encounters have two or three primary diagnoses; 2,100 encounter-code pairs
  repeat.
- **How detected.** P02, P12.
- **Impact.** The 2,806 may be bookings that never took place, which would overstate
  activity by up to 2%. "Primary diagnosis" reports are ambiguous.
- **Handling.** The 2,806 are kept in volume counts (they are encounters in the
  source); repeats are removed in the diagnosis bridge.
  **Action:** confirm whether these are cancellations.

### F14. Sex coded ten ways (Low)

- **What.** `F`, `f`, `Female`, `M`, `m`, `Male`, `1`, `2`, `U` and blank.
- **How detected.** P13.
- **Impact.** None on the four questions. `1` and `2` cannot be mapped without the
  source system's code list.

### F15. Impossible birth dates (Low)

- **What.** 28 patients born after the extract ends, 1,645 born after they registered,
  70 older than 120, and 139 encounters before the patient's birth.
- **How detected.** P14.
- **Impact.** None on the four questions; age-based reporting would be wrong.

### F16. Age and sex against specialty (Low, unverified)

- **What.** 81% of Paediatrics encounters are for adults; 33% of Obstetrics and
  Gynaecology encounters are for male-coded patients.
- **How detected.** P20.
- **Impact.** Either specialty is assigned loosely or patient demographics are wrong.
  The extract cannot tell which; flagged rather than acted on.

## 3. Things that look wrong but are not

- **Tema General Hospital has 9 departments, not 12** (no Neurology, Oncology or
  Psychiatry; P19). Not every hospital offers every specialty; no encounter points
  to a missing department.
- **208 procedures were performed by someone other than the encounter's provider**
  (P09). Normal practice: surgeons, anaesthetists and specialists perform procedures
  on another clinician's patient.
- **The hospital name repeats on every department row.** Redundant storage, not
  an error: every repeat agrees.
- **Most emergency visits span more than one day** (23,128 of 28,542; P07). Visits
  that run past midnight or include observation; not treated as an error.
- **Some same-name, same-birthday patients are different people.** About 13 such
  pairs are expected by chance (F3).
- **Negative charges may be legitimate credits.** Flagged, not corrected (F8).

## 4. Reproducing this document

```powershell
docker compose exec -T db psql -U healthtech_admin -d healthtech -X -f sql/profiling/profile_clinical.sql
```

Run profiling at factor 1 (the supplied extract): scaled copies repeat patient names
and would inflate P15.
