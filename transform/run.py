"""Build the Silver layer from Bronze.

Usage:
    python -m transform.run silver
"""

import argparse
import logging
import time
from pathlib import Path

from extraction.bronze import connect
from extraction.settings import load_settings

log = logging.getLogger("transform")

SQL_DIR = Path(__file__).resolve().parent.parent / "sql"

# SQL files for each layer, run in this order
LAYERS = {
    "silver": [
        "silver/001_create_silver.sql",
        "silver/002_load_interactions.sql",
        "silver/003_load_cases.sql",
    ],
}


def build(conn, layer: str) -> None:
    """Run the layer's SQL files in one transaction: all of them succeed, or nothing changes."""
    with conn.transaction():
        for name in LAYERS[layer]:
            started = time.monotonic()
            conn.execute((SQL_DIR / name).read_text(encoding="utf-8"))
            log.info("%s done in %.1f s", name, time.monotonic() - started)


def main(argv=None) -> None:
    parser = argparse.ArgumentParser(description="Build a layer from Bronze.")
    parser.add_argument("layer", choices=LAYERS)
    args = parser.parse_args(argv)

    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
    with connect(load_settings()) as conn:
        build(conn, args.layer)
        for table in ("silver.interactions", "silver.cases"):
            rows = conn.execute(f"SELECT count(*) FROM {table}").fetchone()[0]
            log.info("%s: %s rows", table, f"{rows:,}")


if __name__ == "__main__":
    main()
