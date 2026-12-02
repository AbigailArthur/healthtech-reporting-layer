# ADR-003: Pre-compute one summary table per question

**Status:** Accepted

## Context

Against the clinical schema the four questions take 1.9-3.5 s at next year's
scale and 3.1-5.0 s at three times that (`docs/evidence/benchmark_summary.txt`).
Cold and warm runs take about the same time, so the cost is aggregating millions
of rows, not reading them from disk. Leadership wants the answers mid-meeting.

## Decision

The refresh computes each answer once and stores it at **exactly the grain the
report shows**:

| Table | One row per | Question |
|---|---|---|
| `agg_specialty_month_volume` | specialty x visit type x month | Q1 |
| `agg_diagnosis_procedure_pair` | diagnosis code x procedure code | Q2 |
| `agg_readmission_specialty_month` | specialty x discharge month | Q3 |
| `agg_revenue_specialty_month` | specialty x billing month | Q4 |

Each has a view (`v_specialty_month_volume`, `v_diagnosis_procedure_pairs`,
`v_readmission_rate`, `v_revenue_specialty_month`) that adds names and is what
the team queries.

**Distinct patients are not additive**: a patient seen in March and April must
count once in a quarter, not twice. So Q1's summary is stored at exactly the
report's grain; adding months together for that column would be wrong, and the
view does not do it.

## Alternatives considered

- **Indexes only.** Rejected: an index helps find a few rows; these queries read
  all of them. Also forbidden on the clinical database.
- **Materialized views over the clinical tables.** Rejected: each would recompute
  from raw data and repeat the cleaning logic four times, and they cannot keep
  history, which provider tracking needs (ADR-004).
- **Query the fact table directly.** Faster than the clinical schema but still
  scans hundreds of thousands of rows per question.

## Consequences

- Each question reads at most 864 rows. Measured: 1.6-3.4 ms warm and under 16 ms
  cold, at both factor 4 and factor 12. Report speed no longer depends on data
  volume; only the nightly refresh does (58 s at factor 4, 3 min 7 s at factor 12).
- Answers are as fresh as the last refresh, which `refresh_log` records.
- `tests/compare_to_baseline.sql` proves every summary reproduces the baseline
  answer row for row (4/4 PASS at factors 1, 4 and 12).
