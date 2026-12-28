"""Read and check the mapping rules in w311_dbt/seeds/*.csv.

The files are dbt seeds: dbt loads them and applies them in the models type_map and
channel_map. This module lets pytest check the rules with Python as well.
"""

import csv
import re
from pathlib import Path

MAPPINGS_DIR = Path(__file__).resolve().parent.parent / "w311_dbt" / "seeds"

RULE_FILES = ("type_rules.csv", "winter_rules.csv", "kind_rules.csv", "channel_rules.csv")


def read_rules(file_name: str) -> list[dict]:
    """Read one rule file and check it: unique priorities, valid patterns, a catch-all last rule."""
    with open(MAPPINGS_DIR / file_name, newline="", encoding="utf-8") as f:
        rows = list(csv.DictReader(f))

    priorities = [int(row["priority"]) for row in rows]
    if len(priorities) != len(set(priorities)):
        raise ValueError(f"{file_name}: two rules have the same priority")
    for row in rows:
        re.compile(row["pattern"])  # raises an error if the pattern is not valid
    last = max(rows, key=lambda row: int(row["priority"]))
    if last["pattern"] != "." or last.get("reason"):
        raise ValueError(f"{file_name}: the last rule must be '.' for every department, so every value gets a result")
    return rows