"""Answer the four leadership questions in one run.

Runs sql/<layer>/q1-q4 in the database container and prints, for each question,
the answer table, its row count and the database time. Long answers are cut to
the first --rows rows; the full answers are in docs/evidence/answers/.

Uses only the Python standard library; psql runs inside the Docker container.

Usage (from anywhere in the repository):
    python scripts/answer_questions.py
    python scripts/answer_questions.py --layer baseline --rows 30
"""

import argparse
import csv
import subprocess
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent

QUESTIONS = [
    ("q1_specialty_volume", "How busy is each specialty, month by month?"),
    ("q2_diagnosis_procedure_pairs", "What conditions and treatments go together?"),
    ("q3_readmission_rate", "Which specialties keep readmitting patients?"),
    ("q4_revenue_by_specialty", "Where does the money come from?"),
]

PSQL = ["docker", "compose", "exec", "-T", "db",
        "psql", "-U", "healthtech_admin", "-d", "healthtech", "-X", "--csv"]


def run_query(query_file):
    """Run one query file; return (header, rows, time_text)."""
    result = subprocess.run(
        PSQL + ["-c", "\\timing on", "-f", query_file],
        cwd=REPO_ROOT, capture_output=True, text=True,
    )
    if result.returncode != 0:
        raise RuntimeError(f"{query_file} failed:\n{result.stderr.strip()}")

    time_text = "time not reported"
    csv_lines = []
    for line in result.stdout.splitlines():
        if line.startswith("Time: "):
            time_text = line[len("Time: "):]
        elif line and line != "Timing is on.":
            csv_lines.append(line)

    parsed = list(csv.reader(csv_lines))
    return parsed[0], parsed[1:], time_text


def is_number(value):
    try:
        float(value)
        return True
    except ValueError:
        return False


def format_table(header, rows):
    """Plain-text table; numbers right-aligned."""
    widths = [len(name) for name in header]
    for row in rows:
        widths = [max(width, len(value)) for width, value in zip(widths, row)]

    def format_row(values):
        cells = [value.rjust(width) if is_number(value) else value.ljust(width)
                 for value, width in zip(values, widths)]
        return " | ".join(cells).rstrip()

    lines = [format_row(header), "-+-".join("-" * width for width in widths)]
    lines.extend(format_row(row) for row in rows)
    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser(description="Answer the four leadership questions.")
    parser.add_argument("--layer", choices=["reporting", "baseline"], default="reporting",
                        help="reporting layer (default) or the clinical schema")
    parser.add_argument("--rows", type=int, default=15,
                        help="rows to show per answer (default 15)")
    args = parser.parse_args()

    for name, question in QUESTIONS:
        query_file = f"sql/{args.layer}/{name}.sql"
        if not (REPO_ROOT / query_file).is_file():
            sys.exit(f"Missing query file: {query_file}")
        try:
            header, rows, time_text = run_query(query_file)
        except (RuntimeError, OSError) as error:
            sys.exit(str(error))

        print(f"\n=== {question}  [{args.layer}: {query_file}]")
        print(format_table(header, rows[:args.rows]))
        if len(rows) > args.rows:
            print(f"... {len(rows) - args.rows} more rows. "
                  f"Full answer: docs/evidence/answers/{name}.csv")
        print(f"({len(rows)} rows)   database time: {time_text}")


if __name__ == "__main__":
    main()
