# ADR-004: Track provider department history, and recover what the past allows

**Status:** Accepted

## Context

Compliance requires that reports about the past reflect where a provider was at
the time. The clinical system stores only each provider's current department.
Encounters have recorded their own department only since 1 July 2025 (F5).
Since then, 37 providers have appeared in two departments: 10 moved once, 27
alternate between two (F6).

## Decision

**From now on:** every refresh compares each provider's current department with
`reporting.provider_department_history`. A change closes the open row
(`valid_to` = the day before) and opens a new one (`valid_from` = today). Rows
are never deleted; the table is not rebuilt by the refresh. A partial unique
index guarantees one open row per provider. This is a type 2 slowly changing
dimension. Tested: a simulated move and move-back produced three correctly dated
rows.

**For the past:** each encounter in `fact_encounter` carries a department and
where it came from (`department_source`).

## How much history is recoverable

| Source | Encounters | Share | Confidence |
|---|---:|---:|---|
| `recorded` on the encounter (from July 2025) | 81,254 | 58.6% | High: written at the time |
| `inferred_single_department` | 52,042 | 37.5% | Medium-high, see below |
| `unknown` | 5,392 | 3.9% | Not recoverable |

**Inferred.** For encounters before July 2025, if a provider has been seen in only
one department in the 14 months since, we assume they were there before too. Two
pieces of evidence support it: for every one of these providers, the department
seen on their encounters matches their current department; and clean moves are
rare (10 among about 320 providers in 14 months, roughly 3% a year). At that
rate, roughly 2-3% of these providers may have moved before July 2025 without leaving a trace,
so a small share of the inferred encounters will carry the wrong department. The
label lets a report include or exclude them.

**Unknown.** 5,307 are pre-July 2025 encounters of providers seen in two
departments, where we cannot tell which one applied; 85 belong to providers
missing from the provider list.

**In one line: partially recoverable. 58.6% is known, 37.5% can be inferred with
medium-high confidence, and 3.9% is lost.**

## Alternatives considered

- **Use the provider's current department for all history.** Rejected: that is
  exactly what compliance flagged.
- **Infer the department of the 27 alternating providers from their split since
  July 2025.** Rejected: it would assign a department to individual encounters
  on a statistical guess.
- **Build history only from encounters.** Insufficient: it shows where work was
  done, not the official assignment, and gives nothing for providers with no
  recent encounters.

## Consequences

- Department history is exact from the first refresh onwards.
- Reports about the past must say which sources they include.
- `sql/reporting/create_reporting_schema.sql` drops this table; it is guarded by
  `-v confirm_rebuild=1` and the README warns that the history must be backed up
  before a rebuild.
