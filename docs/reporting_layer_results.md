# The four questions, re-answered on the reporting layer

This explains, for a reader who is not a database specialist, what changed between
asking the four questions of the clinical system and asking them of the new
reporting layer: the answers, the timings, and why it is faster.

## The short version

The answers are **identical**; only the time it takes to get them has changed.
At next year's volume each question took 2-3.5 seconds and kept slowing as data
grew. It now takes about 2 thousandths of a second, and stays that way however
large the data gets.

| Question | Before (clinical schema) | After (reporting layer) |
|---|---:|---:|
| How busy is each specialty? | 3.45 s | 0.003 s |
| What conditions and treatments go together? | 2.84 s | 0.002 s |
| Which specialties keep readmitting patients? | 2.22 s | 0.002 s |
| Where does the money come from? | 1.86 s | 0.002 s |

Typical time (median of five runs) at next year's volume, about 555,000 visits.
At three times that volume the "before" times rise to 3.1-5.0 s; the "after" times
do not change. Full figures: `docs/evidence/benchmark_summary.txt`.

## Why it was slow

The clinical system stores each visit, diagnosis, procedure and bill as a separate
record, which is the right design for recording care accurately. But to answer
"how busy was Cardiology in March", it has to find every visit, check its
specialty and date, count the visits and count the distinct patients, every time
someone asks. With half a million visits that is a lot of counting, and every
question repeated it from scratch while competing with bedside systems.

Speeding up the search (an index) would not help: the questions do not look for a
few records, they summarise all of them.

## Why it is fast now

**The counting is done once, overnight, instead of every time someone asks.**

Think of a shop. Totalling every receipt whenever the manager asks "how did we do
in March?" is slow. Totalling the day's takings at closing time and writing them
in a ledger means the answer is already there in the morning. The reporting layer
is that ledger.

Each night, one refresh reads the clinical records once, cleans up the known data
problems, and writes four small summary tables, one per question:

| Question | Summary table holds | Rows |
|---|---|---:|
| How busy is each specialty? | Visits and patients per specialty, visit type and month | 864 |
| Conditions and treatments | How many visits had each diagnosis-and-procedure pair | 300 |
| Readmissions | Discharges and readmissions per specialty and month | 289 |
| Revenue | Billed and paid amounts per specialty and month | 288 |

Answering a question now means reading a few hundred ready-made rows instead of
summarising hundreds of thousands. Because those tables stay the same size however
many visits there are, the answers stay fast as the hospitals grow. Only the
overnight refresh grows: about 13 seconds today, 1 minute at next year's volume,
3 minutes at three times that.

## The answers

The same as the diagnosis (`docs/findings.md`, section 1); full tables in
`docs/evidence/answers/`.

1. **How busy is each specialty?** General Medicine is the busiest (16,293 visits
   over two years); outpatient visits are 58% of all activity.
2. **What conditions and treatments go together?** Breast cancer with chemotherapy
   by far (1,619 visits), then common chronic conditions with routine check-ups.
3. **Which specialties keep readmitting patients?** On a standard definition,
   General Surgery (7.2%) and Orthopaedics (7.1%) are highest and Oncology (5.0%)
   lowest. The brief's wording gives about 24% for every specialty and ranks
   Oncology worst, because it counts follow-up appointments and planned returns;
   both versions are shown side by side.
4. **Where does the money come from?** 263.8 million billed and 183.0 million
   received after removing duplicate bills; General Medicine and Oncology lead, and
   inpatient stays bring in 77.5% of the money.

## How we know the answers did not change

An automated check (`tests/compare_to_baseline.sql`) asks every question both ways
and compares the results row by row. All four match exactly, on the real data and
at four and twelve times its size (`docs/evidence/correctness_test.txt`).

## See it for yourself

```powershell
python scripts\answer_before.py    # asks the clinical system directly
python scripts\answer_after.py     # asks the reporting layer
```

Both print the same four answers. Compare the "database time" line at the end of
each: on the supplied data, 220-880 thousandths of a second before and about 2
after. Saved runs: `docs/evidence/answers_baseline_run.txt` and
`docs/evidence/answers_reporting_run.txt`.

## What the speed costs

- **Answers are up to a day old.** They reflect the last nightly refresh, which
  the data-trust scorecard shows (`docs/improvement.md`).
- **A nightly job must run.** It is scheduled, logged, and rolls itself back if
  its checks fail, so a bad night never replaces good figures.
