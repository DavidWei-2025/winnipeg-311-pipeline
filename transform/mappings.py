"""Read and check the mapping rules in w311_dbt/seeds/*.csv.

The files are dbt seeds: dbt loads them and applies them in the models type_map and
channel_map. load_rules is kept for the older build in transform/run.py."""

import csv
import re
from pathlib import Path

MAPPINGS_DIR = Path(__file__).resolve().parent.parent / "w311_dbt" / "seeds"

# CSV file -> (table, columns in CSV order)
RULE_FILES = {
    "type_rules.csv": ("silver.type_rules", ["priority", "reason", "pattern", "service_group", "is_winter"]),
    "winter_rules.csv": ("silver.winter_rules", ["priority", "pattern", "winter_group"]),
    "kind_rules.csv": ("silver.kind_rules", ["priority", "pattern", "request_kind"]),
    "channel_rules.csv": ("silver.channel_rules", ["priority", "pattern", "channel_group"]),
}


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


def load_rules(conn) -> None:
    """Replace the contents of each rules table with its CSV file. Runs inside the caller's transaction."""
    for file_name, (table, columns) in RULE_FILES.items():
        rows = read_rules(file_name)
        conn.execute(f"TRUNCATE {table}")
        with conn.cursor().copy(f"COPY {table} ({', '.join(columns)}) FROM STDIN") as copy:
            for row in rows:
                # An empty department means "any department": store it as NULL
                copy.write_row([row[c] if row[c] != "" else None for c in columns])
