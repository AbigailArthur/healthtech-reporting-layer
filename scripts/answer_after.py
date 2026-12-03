"""Answer the four questions against the reporting layer (the "after").

Usage:
    python scripts/answer_after.py
    python scripts/answer_after.py --rows 30 --save docs/evidence/answers_reporting_run.txt
"""

from answer_questions import main

if __name__ == "__main__":
    main(fixed_layer="reporting")
