"""Answer the four questions against the clinical schema as-is (the "before").

Usage:
    python scripts/answer_before.py
    python scripts/answer_before.py --rows 30 --save docs/evidence/answers_baseline_run.txt
"""

from answer_questions import main

if __name__ == "__main__":
    main(fixed_layer="baseline")
