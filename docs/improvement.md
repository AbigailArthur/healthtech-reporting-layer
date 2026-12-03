# Improvement beyond the brief: a data-trust scorecard with a safety gate

## The problem it solves

The reporting layer makes the four answers fast. Fast is not the same as
trustworthy. The diagnosis found 16 data problems (`docs/findings.md`), and
nothing in the brief tells Efua's team, on the morning of a leadership meeting:

- whether last night's refresh actually ran;
- whether the numbers still reconcile with the clinical system;
- whether the known data problems are getting better or worse.

Without that, a bad extract or a refresh that silently stopped would put wrong or
stale figures in front of leadership. That is the "black box" Efua cancelled the
previous contractor over.

## What it is worth to Efua and her team

- **Confidence before every meeting.** One query answers "can I present these
  numbers today?"
- **Wrong numbers never replace right ones.** A refresh that fails a
  reconciliation check rolls back; leadership keeps seeing the last good data.
- **Remediation becomes measurable.** The client memo asks finance, medical
  records and clinical teams to fix specific problems. The scorecard shows each
  count falling as they do, refresh by refresh.
- **Anyone can run and read it.** Plain SQL, plain-language check names, no
  specialist knowledge, which answers the brief's "not a black box one analyst
  alone runs".

## What it does

Every refresh records 13 checks in `reporting.data_quality_result`;
`reporting.v_data_trust_scorecard` adds data freshness and shows each check's
value, its value at the previous refresh, the change, and a status.

| Code | Check | Status rule | Linked finding |
|---|---|---|---|
| DQ00 | Hours since last successful refresh | WARN over 26 hours | - |
| DQ01 | Encounters not matching the source count | FAIL if not 0 | - |
| DQ02 | Volume summary not matching the encounters | FAIL if not 0 | - |
| DQ03 | Revenue summary not matching the bills | FAIL if not 0 | - |
| DQ04 | Duplicate bills removed | WARN if not 0 | F4 |
| DQ05 | Bills for encounters not in the extract | WARN if not 0 | F7 |
| DQ06 | Encounters for patients not in the extract | WARN if not 0 | F7 |
| DQ07 | Encounters for providers not in the extract | WARN if not 0 | F7 |
| DQ08 | Patients with visits after a recorded death | WARN if not 0 | F2 |
| DQ09 | Encounters discharged before admission | WARN if not 0 | F10 |
| DQ10 | Encounters never discharged | WARN if not 0 | F10 |
| DQ11 | Bills with a negative charge | WARN if not 0 | F8 |
| DQ12 | Encounters with unknown department | INFO | F5 |
| DQ13 | Provider department changes recorded | INFO | F6 |

**The safety gate.** After the checks, the refresh decides whether to commit:

- any **FAIL** rolls the whole refresh back;
- with **strict mode** (`-v strict=1`), any **WARN** also rolls it back, for the
  refresh before a board meeting when only clean data should be published.

## What the scorecard looks like

Snapshot after refresh 7 (03 Dec 2026 07:32 UTC), on the supplied extract:

| Code | Check | Measured | Previous | Change | Status |
|---|---|---:|---:|---:|---|
| DQ00 | Hours since last successful refresh | 6.8 |  |  | **PASS** |
| DQ01 | Encounters not matching the source count | 0 | 0 | 0 | **PASS** |
| DQ02 | Volume summary not matching the encounters | 0 | 0 | 0 | **PASS** |
| DQ03 | Revenue summary not matching the bills | 0.00 | 0.00 | 0.00 | **PASS** |
| DQ04 | Duplicate bills removed | 419 | 419 | 0 | **WARN** |
| DQ05 | Bills for encounters not in the extract | 311 | 311 | 0 | **WARN** |
| DQ06 | Encounters for patients not in the extract | 95 | 95 | 0 | **WARN** |
| DQ07 | Encounters for providers not in the extract | 240 | 240 | 0 | **WARN** |
| DQ08 | Patients with visits after a recorded death | 1812 | 1812 | 0 | **WARN** |
| DQ09 | Encounters discharged before admission | 180 | 180 | 0 | **WARN** |
| DQ10 | Encounters never discharged | 565 | 565 | 0 | **WARN** |
| DQ11 | Bills with a negative charge | 140 | 140 | 0 | **WARN** |
| DQ12 | Encounters with unknown department | 5392 | 5392 | 0 | **INFO** |
| DQ13 | Provider department changes recorded | 0 | 0 | 0 | **INFO** |

## How the team uses it

Each morning, or before a meeting:

```powershell
docker compose exec -T db psql -U healthtech_admin -d healthtech -X -f sql/reporting/data_trust_scorecard.sql
```

- All of DQ00-DQ03 **PASS**: the numbers are current and reconcile; present them.
- DQ00 **WARN**: the nightly refresh has not run; check `reporting.refresh_log`.
- A WARN count **rising** in the change column: a new data problem in the latest
  extract; raise it with the owning team before quoting affected figures.

Strict refresh before a board meeting:

```powershell
docker compose exec -T db psql -U healthtech_admin -d healthtech -X -v strict=1 -f sql/reporting/refresh_reporting.sql
```

## Evidence

- **Normal refresh:** 14 rows; DQ01-DQ03 PASS, DQ04-DQ11 WARN with the counts from
  the findings, DQ12-DQ13 INFO.
- **Safety gate:** `docs/evidence/data_trust_gate_test.txt`. A strict refresh
  failed on the eight warnings with exit code 3, and the reporting data before
  and after was identical: same refresh number, encounter count and timestamp.
- **Failure path:** a deliberately broken copy of the refresh that dropped one
  encounter was caught by DQ01 (FAIL) and rolled back.
- **No regression:** `tests/compare_to_baseline.sql` still passes 4/4.

## Files

- `sql/reporting/create_data_trust_scorecard.sql`: results table and view
- `sql/reporting/refresh_reporting.sql`: the checks and the gate (end of script)
- `sql/reporting/data_trust_scorecard.sql`: the morning query

## Limits and next steps

- The scorecard reports; it does not notify. The next step is to have the
  nightly scheduled task send an email when the refresh exits with an error.
- Thresholds are "zero or warn". Once the teams have cleaned the data, tolerance
  bands (for example, warn only if duplicates rise) would cut noise.
