# HealthTech Analytics: a reporting layer for leadership reports

Leadership needs four answers fast enough to pull up mid-meeting, but the clinical
database was built to record care, not to summarise it, and every report slowed
bedside systems. This project diagnoses the clinical data, then builds a separate
reporting layer on PostgreSQL that answers all four questions in milliseconds,
never writes to the clinical data, and refreshes nightly with built-in checks.

| | Clinical schema (before) | Reporting layer (after) |
|---|---:|---:|
| Warm median, factor 4 (~555k encounters) | 1.9-3.5 s | 1.6-3.4 ms |
| Warm median, factor 12 (3x) | 3.1-5.0 s | 1.6-2.6 ms |
| Worst cold run, factor 12 | 5.5 s | 15 ms |
| Same answers as the clinical schema | - | 4/4 PASS at factors 1, 4 and 12 |

## Where to find each deliverable

| Brief | Where |
|---|---|
| Diagnosis: four questions on the clinical schema, timings, ranked findings | [`docs/findings.md`](docs/findings.md) |
| ERDs: source and reporting schema, plus the refresh data flow | [`docs/erd/`](docs/erd/) (images below) |
| DDL | [`sql/reporting/create_reporting_schema.sql`](sql/reporting/create_reporting_schema.sql) |
| Load logic with refresh behaviour | [`sql/reporting/refresh_reporting.sql`](sql/reporting/refresh_reporting.sql) |
| Four questions re-answered, with timings, explained for a non-DBA | [`docs/reporting_layer_results.md`](docs/reporting_layer_results.md), [`sql/reporting/`](sql/reporting/), [`docs/evidence/benchmark_summary.txt`](docs/evidence/benchmark_summary.txt) |
| ADRs (grain, many-to-many, pre-computation, provider history, refresh) | [`docs/adr/`](docs/adr/) |
| Provider history: what is recoverable, with confidence | [`docs/adr/ADR-004-provider-department-history.md`](docs/adr/ADR-004-provider-department-history.md) |
| NoSQL memo | [`docs/nosql_memo.md`](docs/nosql_memo.md) |
| One-page memo to Dr. Mensah | [`docs/memo_dr_mensah.md`](docs/memo_dr_mensah.md) |
| Improvement beyond the brief: data-trust scorecard and safety gate | [`docs/improvement.md`](docs/improvement.md) |
| Evidence: profiling output, answers, correctness test, gate test | [`docs/evidence/`](docs/evidence/) |

## Architecture

![Data flow and refresh](docs/erd/data_flow.png)

The clinical schema is loaded from the supplied extract and only ever read. Each
night one SQL script rebuilds the reporting schema in a single transaction, as a
role that can only read the clinical tables. It records 13 data-quality checks;
if a reconciliation check fails, the whole refresh rolls back and the previous
reporting data stays in place.

![Source schema](docs/erd/source_schema.png)

![Reporting schema](docs/erd/reporting_schema.png)

The diagrams are generated from the database catalog by
[`docs/erd/generate_erd.sql`](docs/erd/generate_erd.sql), so they match the SQL.
Edit them in draw.io (`docs/erd/healthtech_erd.drawio`).

## Prerequisites

Tested with these versions on Windows 11:

| Tool | Version |
|---|---|
| Docker Desktop (Engine / Compose) | 29.9.3 / v5.7.1 |
| PostgreSQL (container image) | 16.16 (`postgres:16.16`, pinned in `compose.yaml`) |
| Git for Windows | 2.56 |
| Windows PowerShell | 5.1 |
| Python | 3.8 or later (standard library only) |

No locally installed PostgreSQL is needed: `psql` runs inside the container.
Python is used only by `scripts/answer_questions.py`, with the standard library alone. Allow about 6 GB of disk for the database at factor 12.

## Setup

All commands are PowerShell, run from the repository root.

```powershell
Copy-Item .env.example .env      # then set POSTGRES_PASSWORD in .env (letters and digits)
docker compose up -d --wait      # PostgreSQL 16.16, capped at 2 CPUs / 2 GB
```

`.env` is git-ignored; never commit it. The container is reachable only from this
machine (`127.0.0.1:5432`) and mounts the project read-only, so it cannot change
the supplied data in `data/raw/`.

## Run everything

```powershell
python run_all.py                       # safe: refresh, prove, answer before/after, scorecard
python run_all.py --from-scratch --yes  # also reload the data and rebuild the schema
```

Each step prints OK or FAILED with its time, and the run stops at the first
failure. `--from-scratch` drops the provider department history, so back it up
first (see "Before rebuilding the reporting schema"). The steps it runs are the
ones listed under Run order below.

## Run order

Every script is safe to re-run. Scripts that drop data refuse to run without an
explicit confirmation flag.

```powershell
# 1. Load the clinical extract (all or nothing)
docker compose exec -T db psql -U healthtech_admin -d healthtech -X -v confirm_reload=1 -f sql/clinical/load_clinical.sql

# 2. Profile data quality (run at factor 1; output saved in docs/evidence/)
docker compose exec -T db psql -U healthtech_admin -d healthtech -X -f sql/profiling/profile_clinical.sql

# 3. Create the reporting schema and the data-trust scorecard
docker compose exec -T db psql -U healthtech_admin -d healthtech -X -v confirm_rebuild=1 -f sql/reporting/create_reporting_schema.sql
docker compose exec -T db psql -U healthtech_admin -d healthtech -X -f sql/reporting/create_data_trust_scorecard.sql

# 4. Refresh the reporting layer (prints the run summary and the scorecard)
docker compose exec -T db psql -U healthtech_admin -d healthtech -X -f sql/reporting/refresh_reporting.sql

# 5. Prove the reporting layer gives the same answers as the clinical schema
docker compose exec -T db psql -U healthtech_admin -d healthtech -X -f tests/compare_to_baseline.sql
```

### Answer the four questions: before and after

```powershell
python scripts\answer_before.py   # clinical schema as-is (deliverable 1)
python scripts\answer_after.py    # reporting layer (deliverable 2)
```

Each prints the four questions, their answers (first 15 rows; `--rows` shows
more) and the database time. The answers are identical; only the time differs.
`--save PATH` also writes the output to a file; the saved runs are in
`docs/evidence/answers_baseline_run.txt` and `docs/evidence/answers_reporting_run.txt`.
Both use the shared `scripts/answer_questions.py`.

### Scaling and benchmarking

The supplied bundle did not include `scale_up.py` or the program's measurement
template, so both were written for this project:

- `sql/clinical/scale_clinical.sql -v factor=N` copies every patient with their
  encounters, diagnoses, procedures and bills N times under new IDs, inside the
  database and in one transaction. Providers and reference data are shared.
  Data problems scale with the data. Re-runnable at any factor; factor 1 restores
  the supplied extract.
- `scripts/benchmark.ps1 -Layer baseline|reporting -Factor N` times each question
  once cold (database stopped, operating-system file cache dropped, restarted)
  and five times warm, reporting the median. Every run is appended to
  `benchmarks/results.csv`.

```powershell
docker compose exec -T db psql -U healthtech_admin -d healthtech -X -v factor=4 -f sql/clinical/scale_clinical.sql
docker compose exec -T db psql -U healthtech_admin -d healthtech -X -f sql/reporting/refresh_reporting.sql
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\benchmark.ps1 -Layer baseline -Factor 4
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\benchmark.ps1 -Layer reporting -Factor 4
```

Factor 4 (554,752 encounters) matches the brief's "about half a million"; factor 12
is three times that. Answers and profiling use factor 1, the real extract: scaled
copies are for timing only.

`sql/baseline/` and `sql/reporting/` hold the same four question files under the
same names. The benchmark and the correctness test pair them by name.

## Refresh schedule

Nightly at 02:00, through Windows Task Scheduler. `scripts/run_refresh.ps1` runs
the refresh, saves its output to `logs/` (git-ignored) and exits non-zero if the
refresh failed or its safety gate rolled it back.

Register the task once. Docker Desktop must be running. The settings let the task
run on battery, wake the machine at 02:00, and catch up if 02:00 was missed;
Windows' default skips scheduled tasks on battery, which skipped the first two
nightly runs on a laptop:

```powershell
$action  = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$PWD\scripts\run_refresh.ps1`""
$trigger = New-ScheduledTaskTrigger -Daily -At 2am
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -WakeToRun
Register-ScheduledTask -TaskName 'HealthTech reporting refresh' -Action $action -Trigger $trigger -Settings $settings -Description 'Nightly rebuild of the reporting schema'
```

Run it now to test, then check the result:

```powershell
Start-ScheduledTask -TaskName 'HealthTech reporting refresh'
docker compose exec -T db psql -U healthtech_admin -d healthtech -X -f sql/reporting/data_trust_scorecard.sql
```

Every run is also recorded in `reporting.refresh_log`. Before a board meeting,
`scripts\run_refresh.ps1 -Strict` refuses to publish if any data-quality check
warns.

## Before rebuilding the reporting schema

`create_reporting_schema.sql` drops the provider department history, which is
built up night by night and cannot be recreated. Back it up first:

```powershell
docker compose exec -T db pg_dump -U healthtech_admin -d healthtech --data-only -t reporting.provider_department_history -f /tmp/provider_history.sql
docker compose cp db:/tmp/provider_history.sql "$HOME\provider_history_backup.sql"
```

## Pre-commit checks

Run before every commit:

```powershell
git grep -lIP --untracked '\A\x{FEFF}'   # files starting with a UTF-8 BOM: expect no output
git ls-files --eol                       # expect i/lf, except CRLF for .ps1 and the supplied CSVs
git diff --cached --check                # trailing whitespace: expect no output
```

The BOM check relies on Git for Windows matching in Unicode mode. On other
systems use `git grep -lIP --untracked '\A\xEF\xBB\xBF'`.

`.gitattributes` stores the supplied CSVs byte for byte (`binary`), and
`.editorconfig` saves files as UTF-8 without a BOM, with LF endings and a final
newline.

## Repository layout

```
compose.yaml, .env.example     PostgreSQL 16.16 in Docker
data/raw/                      supplied clinical extract, unmodified (SHA-256 checked)
sql/clinical/                  supplied schema, transactional load, scaling
sql/profiling/                 20 labelled data-quality checks (P01-P20)
sql/baseline/                  the four questions against the clinical schema
sql/reporting/                 reporting DDL, refresh, scorecard, four questions
tests/                         reporting-vs-baseline correctness test
scripts/                       benchmark runner, scheduled refresh wrapper
benchmarks/results.csv         every timed run
docs/                          findings, ADRs, memos, improvement, ERDs, evidence
```

## Stopping and starting

```powershell
docker compose stop          # stop; data is kept in the pgdata volume
docker compose up -d --wait  # start again
```

`docker compose down -v` also deletes the volume and all loaded data.
