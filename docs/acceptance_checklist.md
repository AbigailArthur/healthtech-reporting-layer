# Acceptance checklist

Each requirement of the brief and the grading rubric, where it is implemented, how
it was validated, and the evidence. Status is **Done** only where the check was
actually run and its output inspected.

## Brief: deliverables

| Requirement | Implementation | Validation | Evidence | Status |
|---|---|---|---|---|
| Four questions answered on the clinical schema as-is | `sql/baseline/q1-q4` | Run at factors 1, 4, 12; results inspected | `docs/evidence/answers/`, `docs/findings.md` section 1 | Done |
| Baseline timings at default factor and 3x | `scripts/benchmark.ps1` | 1 cold + 5 warm runs per query | `benchmarks/results.csv`, `docs/evidence/benchmark_summary.txt` | Done |
| Findings memo: every problem, how detected, impact, ranked by risk | `docs/findings.md` | Every count traced to a profiling check P01-P20 | `docs/evidence/profiling_results.txt` | Done |
| Things that look wrong but are not | `docs/findings.md` section 3 | Six cases with reasons | `docs/findings.md` | Done |
| ERD of the source system and the design | `docs/erd/generate_erd.sql`, `docs/erd/healthtech_erd.drawio` | Generated from the database catalog; 8 + 15 tables, 9 + 15 relationships, no broken links | `docs/erd/` | Done |
| DDL on PostgreSQL | `sql/reporting/create_reporting_schema.sql` | Created 14 tables and 4 views; refusal guard tested | Commit `a6d1e7a` | Done |
| Load logic with refresh behaviour | `sql/reporting/refresh_reporting.sql` | Refreshed at factors 1, 4, 12; rerun gives identical results | `reporting.refresh_log` | Done |
| Four questions re-answered on the layer, with timings | `sql/reporting/q1-q4` | Same benchmark method, factors 4 and 12 | `docs/evidence/benchmark_summary.txt` | Done |
| Re-answers explained for a smart non-DBA | `docs/reporting_layer_results.md`, `scripts/answer_before.py`, `scripts/answer_after.py` | Before and after runs saved; identical answers | `docs/evidence/answers_baseline_run.txt`, `docs/evidence/answers_reporting_run.txt` | Done |
| Layer gives the same answers as the clinical schema | `tests/compare_to_baseline.sql` | 4/4 PASS at factors 1, 4, 12; sabotaged query correctly FAILS | `docs/evidence/correctness_test.txt` | Done |
| ADR: what one row of the central table means | `docs/adr/ADR-001-fact-grain.md` | Reviewed against DDL | - | Done |
| ADR: diagnosis-procedure many-to-many | `docs/adr/ADR-002-diagnosis-procedure-bridge.md` | Reviewed against DDL | - | Done |
| ADR: what was pre-computed | `docs/adr/ADR-003-precomputed-aggregates.md` | Reviewed against DDL and timings | - | Done |
| ADR: provider department history | `docs/adr/ADR-004-provider-department-history.md` | Simulated move and move-back gave three correct rows | - | Done |
| Provider history recoverability with confidence | ADR-004 | Counts from `fact_encounter.department_source` | 58.6% recorded, 37.5% inferred, 3.9% lost | Done |
| NoSQL memo | `docs/nosql_memo.md` | Tied to measured workloads and findings | - | Done |
| One-page memo to Dr. Mensah | `docs/memo_dr_mensah.md` | 494 words; business language; caveats listed | - | Done |
| Improvement beyond the brief | `docs/improvement.md`, `sql/reporting/create_data_trust_scorecard.sql` | Scorecard after each refresh; strict refresh rolled back with data unchanged; sabotaged refresh caught by DQ01 | `docs/evidence/data_trust_gate_test.txt` | Done |
| Readmission definition holes stated | `sql/baseline/q3`, findings F1 | Literal and refined rates side by side per specialty | `docs/evidence/answers/q3_readmission_rate.csv` | Done |

## Brief: constraints

| Requirement | Implementation | Validation | Evidence | Status |
|---|---|---|---|---|
| PostgreSQL only, no new products | `compose.yaml` (`postgres:16.16`) | No other database or extension used | `docs/nosql_memo.md` | Done |
| Reporting layer separate from clinical data | `reporting` schema | - | ADR-005 | Done |
| Clinical data never touched by the layer | Refresh runs as `reporting_refresh`, SELECT-only on `clinical` | DELETE and CREATE INDEX as that role both fail with `permission denied` | ADR-005 | Done |
| Supplied data not modified | `data/raw/`, read-only container mount | SHA-256 of all 9 files matched the bundle; write in the container failed with `Read-only file system` | Commit `00af528` | Done |
| Provider department history tracked from now on | `reporting.provider_department_history` | Type 2 test (move, move back) | ADR-004 | Done |
| Holds at next year's scale and 3x | Pre-computed summaries | Reporting timings flat from factor 4 to 12; refresh 58 s and 3 min 7 s | `docs/evidence/benchmark_summary.txt` | Done |
| Refreshed on a documented schedule | `scripts/run_refresh.ps1`, Windows Task Scheduler, README | Task registered; run of 3 Dec 07:31 succeeded (result 0, refresh 7) | `reporting.refresh_log` | Partly: runs correctly when started (3 Dec 07:31 and 4 Dec 05:39, result 0, logged). The scheduled 02:00 runs on 3 and 4 Dec were skipped by the Windows on-battery rule; fixed on 4 Dec. In production the job belongs on an always-on server. |
| Understandable from a diagram and rationale | Data-flow page of the ERD; ADR-005 | - | `docs/erd/` | Done |

## Rubric

| Criterion | Where the evidence is | Status |
|---|---|---|
| Analyze: diagnosis with real timings, misleading problems, ranked by risk | `docs/findings.md`, `benchmarks/results.csv`, `docs/evidence/profiling_results.txt` | Done |
| Apply/Create: reporting layer within budget at default and 3x, source preserved, refresh proven | `sql/reporting/`, `tests/`, `docs/evidence/` | Done |
| Evaluate: judgements defended, provider history honest, NoSQL memo | `docs/adr/`, `docs/nosql_memo.md` | Done |
| Evaluate/Create: client memo | `docs/memo_dr_mensah.md` | Done |
| Evaluate/Create: improvement beyond the brief | `docs/improvement.md`, gate test evidence | Done |

## Quality checks (from earlier feedback)

| Check | How | Status |
|---|---|---|
| No UTF-8 BOMs | `git grep -lIP --untracked '\A\x{FEFF}'` before every commit; proven to catch a planted BOM | Done |
| Consistent line endings | `.gitattributes`, `git ls-files --eol` | Done |
| No trailing whitespace | `git diff --cached --check` before every commit | Done |
| Loads in a transaction, destructive scripts guarded | `confirm_reload`, `confirm_rebuild`, `factor` validation | Done |
| Reproducible outputs (no `CURRENT_DATE` in reports) | Readmission window anchored to the last admission in the extract | Done |
| Reports exposed as views | `reporting.v_*` | Done |
| Constraints in the solution | Primary keys, foreign keys, CHECK constraints in the reporting DDL | Done |
| Findings cite the check that produced them | P01-P20 throughout `docs/findings.md` | Done |
| No patient identifiers in shared output | Profiling and answers print counts and codes only | Done |
| Versions pinned | `postgres:16.16`, `alpine:3.20`, README prerequisites | Done |
| Secrets not committed | `.env` git-ignored; `.env.example` has no password | Done |
| Single entry point for setup | `python run_all.py` (stops at the first failure; tested in default, from-scratch and failure cases) | Done |

## Open items

1. **Export the three## Open items

1. **Observe an automatic nightly run.** On-battery runs are now allowed and the task
   wakes the machine; confirm a refresh near 02:00 on 5 Dec in `reporting.refresh_log`.
2. **VS Code shows false SQL errors** from an extension using another SQL dialect.
   This does not affect the results; configure the extension for PostgreSQL.

Completed since the first draft: ERD images exported (`docs/erd/*.png`) and the
repository pushed to GitHub, where the README renders.
