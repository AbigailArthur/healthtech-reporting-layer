"""Run the HealthTech reporting pipeline end to end.

Default (safe to run at any time):
    start the database, refresh the reporting layer, prove it matches the
    clinical schema, answer the four questions before and after, and show the
    data-trust scorecard.

--from-scratch --yes adds, before the refresh:
    reload the clinical extract, profile it, rebuild the reporting schema and
    create the scorecard objects. This DROPS the provider department history,
    which is why it needs --yes as well.

Stops at the first failing step. Uses only the Python standard library.

Usage (from the repository root):
    python run_all.py
    python run_all.py --from-scratch --yes
"""

import argparse
import subprocess
import sys
import time
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent

COMPOSE_UP = ["docker", "compose", "up", "-d", "--wait"]
PSQL = ["docker", "compose", "exec", "-T", "db",
        "psql", "-U", "healthtech_admin", "-d", "healthtech", "-X"]


def psql(*args):
    return PSQL + list(args)


def python_script(path, *args):
    return [sys.executable, path] + list(args)


def check_correctness(output):
    """The test prints one row per question; all four must say PASS."""
    passes = sum(1 for line in output.splitlines() if line.rstrip().endswith("| PASS"))
    if passes != 4:
        return f"expected 4 PASS rows, found {passes}"
    return None


def build_steps(from_scratch, rows):
    steps = [("Start the database", COMPOSE_UP, None)]
    if from_scratch:
        steps += [
            ("Load the clinical extract",
             psql("-v", "confirm_reload=1", "-f", "sql/clinical/load_clinical.sql"), None),
            ("Profile data quality (P01-P20)",
             psql("-f", "sql/profiling/profile_clinical.sql"), None),
            ("Create the reporting schema",
             psql("-v", "confirm_rebuild=1", "-f", "sql/reporting/create_reporting_schema.sql"), None),
            ("Create the data-trust scorecard",
             psql("-f", "sql/reporting/create_data_trust_scorecard.sql"), None),
        ]
    steps += [
        ("Refresh the reporting layer",
         psql("-f", "sql/reporting/refresh_reporting.sql"), None),
        ("Prove the layer matches the clinical schema",
         psql("-f", "tests/compare_to_baseline.sql"), check_correctness),
        ("Answer the four questions: before (clinical schema)",
         python_script("scripts/answer_before.py", "--rows", str(rows)), None),
        ("Answer the four questions: after (reporting layer)",
         python_script("scripts/answer_after.py", "--rows", str(rows)), None),
        ("Data-trust scorecard",
         psql("-f", "sql/reporting/data_trust_scorecard.sql"), None),
    ]
    return steps


def run_step(number, total, name, command, check):
    print(f"\n[{number}/{total}] {name}", flush=True)
    started = time.perf_counter()
    if check is None:
        result = subprocess.run(command, cwd=REPO_ROOT)
        problem = None if result.returncode == 0 else f"exit code {result.returncode}"
    else:
        result = subprocess.run(command, cwd=REPO_ROOT, capture_output=True, text=True)
        print(result.stdout, end="")
        print(result.stderr, end="", file=sys.stderr)
        problem = f"exit code {result.returncode}" if result.returncode != 0 else check(result.stdout)
    seconds = time.perf_counter() - started
    status = "OK" if problem is None else f"FAILED ({problem})"
    print(f"[{number}/{total}] {name}: {status} in {seconds:.1f} s", flush=True)
    return problem is None, seconds


def main():
    parser = argparse.ArgumentParser(description="Run the reporting pipeline end to end.")
    parser.add_argument("--from-scratch", action="store_true",
                        help="reload the clinical data and rebuild the reporting schema first")
    parser.add_argument("--yes", action="store_true",
                        help="confirm --from-scratch (it drops the provider department history)")
    parser.add_argument("--rows", type=int, default=5,
                        help="rows to show per answer (default 5)")
    args = parser.parse_args()

    if args.from_scratch and not args.yes:
        sys.exit("--from-scratch drops the provider department history. "
                 "Back it up (see README), then re-run with --from-scratch --yes.")

    steps = build_steps(args.from_scratch, args.rows)
    summary = []
    for number, (name, command, check) in enumerate(steps, start=1):
        try:
            ok, seconds = run_step(number, len(steps), name, command, check)
        except OSError as error:
            ok, seconds = False, 0.0
            print(f"Could not start the step: {error}", file=sys.stderr)
        summary.append((name, ok, seconds))
        if not ok:
            break

    print("\nSummary")
    for name, ok, seconds in summary:
        print(f"  {'OK    ' if ok else 'FAILED'} {seconds:6.1f} s  {name}")
    skipped = len(steps) - len(summary)
    if skipped:
        print(f"  {skipped} later step(s) not run")
    sys.exit(0 if all(ok for _, ok, _ in summary) and not skipped else 1)


if __name__ == "__main__":
    main()
