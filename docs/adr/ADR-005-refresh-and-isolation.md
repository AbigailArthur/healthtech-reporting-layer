# ADR-005: Nightly full rebuild, in one transaction, under a read-only role

**Status:** Accepted

## Context

Analyst queries were slowing bedside systems, and leadership approved the
reporting layer on condition that the clinical database is never touched. The
previous contractor's solution was unreadable stored procedures. Efua wants a
documented schedule and something more than one analyst can run.

## Decision

- **One readable SQL script**, `sql/reporting/refresh_reporting.sql`, rebuilds the
  facts, bridges and summary tables from scratch, updates the dimensions and
  appends to the provider history.
- **One transaction.** If any step fails, everything rolls back and last night's
  reporting data stays as it was.
- **A dedicated role.** The work runs as `reporting_refresh`, which can only *read*
  the clinical schema. Writing to it fails with `permission denied` (tested for
  both deleting data and creating an index).
- **Every run is logged** in `reporting.refresh_log`: start, finish, source and
  fact row counts, duplicate bills removed, orphan bills excluded, provider moves
  recorded.
- **Schedule: nightly at 02:00**, outside clinical hours, by the operating
  system's scheduler running the documented command (see README). At next year's
  volume a refresh takes about a minute.

## Alternatives considered

- **Incremental loading** (only new or changed rows). Rejected for now: the source
  has no reliable change timestamps, and a one-minute full rebuild is simpler and
  cannot drift out of sync. Revisit if the refresh approaches an hour.
- **Stored procedures or a scheduling extension inside PostgreSQL.** Rejected: the
  contractor's procedures were the problem Efua cancelled, and a new extension is
  a new product this year.
- **Refreshing during the day.** Rejected: the refresh reads every clinical table.

## Consequences

- The clinical tables are read once a night instead of on every report.
- Reports are up to a day old; `refresh_log` shows exactly how old.
- In this lab the reporting schema lives in the same database as the clinical
  extract. In production it would read from the nightly extract or a replica,
  not the live clinical database; the read-only role works the same either way.
