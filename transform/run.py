"""Build the Silver and Gold layers.

Usage:
    python -m transform.run silver   # rebuild all Silver tables
    python -m transform.run maps     # only re-apply mappings/*.csv
    python -m transform.run gold     # rebuild the Gold star schema and summaries
"""

import argparse
import logging
import time
from pathlib import Path

from extraction.bronze import connect
from extraction.settings import load_settings

from .mappings import load_rules

log = logging.getLogger("transform")

SQL_DIR = Path(__file__).resolve().parent.parent / "sql"

# Steps for each layer, run in this order: SQL files, or Python functions that take the connection
LAYERS = {
    "silver": [
        "silver/001_create_silver.sql",
        "silver/002_load_interactions.sql",
        "silver/003_load_cases.sql",
        load_rules,  # a Python step: load mappings/*.csv into the rules tables
        "silver/004_build_maps.sql",
    ],
    # Star schema and summary tables for reports, built from Silver
    "gold": [
        "gold/001_create_gold.sql",
        "gold/002_load_dims.sql",
        "gold/003_load_fact.sql",
        "gold/004_load_summaries.sql",
    ],
    # Only re-apply the mapping rules (after editing mappings/*.csv): seconds instead of minutes
    "maps": [
        "silver/001_create_silver.sql",
        load_rules,
        "silver/004_build_maps.sql",
    ],
}

# Tables whose row counts are logged after each layer is built
TABLES = {
    "silver": ["silver.interactions", "silver.cases", "silver.type_map", "silver.channel_map"],
    "maps": ["silver.type_map", "silver.channel_map"],
    "gold": ["gold.dim_date", "gold.dim_service", "gold.dim_channel", "gold.dim_location",
             "gold.fact_cases", "gold.monthly_service_summary", "gold.open_backlog"],
}


def build(conn, layer: str) -> None:
    """Run the layer's steps in one transaction: all of them succeed, or nothing changes."""
    with conn.transaction():
        for step in LAYERS[layer]:
            started = time.monotonic()
            if callable(step):
                step(conn)
                name = step.__name__
            else:
                conn.execute((SQL_DIR / step).read_text(encoding="utf-8"))
                name = step
            log.info("%s done in %.1f s", name, time.monotonic() - started)


def main(argv=None) -> None:
    parser = argparse.ArgumentParser(description="Build a layer from Bronze.")
    parser.add_argument("layer", choices=LAYERS)
    args = parser.parse_args(argv)

    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
    with connect(load_settings()) as conn:
        build(conn, args.layer)
        for table in TABLES[args.layer]:
            rows = conn.execute(f"SELECT count(*) FROM {table}").fetchone()[0]
            log.info("%s: %s rows", table, f"{rows:,}")


if __name__ == "__main__":
    main()
