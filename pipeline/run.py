"""Run the whole pipeline: load Bronze from the portal, then build and test Silver and Gold with dbt.

Usage (from the project folder):

    python -m pipeline.run                    # daily run: export, then dbt build --target prod
    python -m pipeline.run --skip-export      # rebuild Silver and Gold from the Bronze data already loaded
    python -m pipeline.run --target dev       # build in dbt_silver and dbt_gold instead, to try a change

The run stops at the first step that fails and exits with code 1, so a scheduler can tell
that it failed. Each run is logged on screen and in logs/pipeline_YYYY-MM-DD.log.
"""

import argparse
import logging
import sys
import time
from collections import Counter
from datetime import date
from pathlib import Path

from dotenv import load_dotenv

PROJECT_DIR = Path(__file__).resolve().parent.parent
DBT_DIR = PROJECT_DIR / "w311_dbt"
LOG_DIR = PROJECT_DIR / "logs"

log = logging.getLogger("pipeline")


def setup_logging() -> Path:
    """Log to the screen and to one file per day."""
    LOG_DIR.mkdir(exist_ok=True)
    log_file = LOG_DIR / f"pipeline_{date.today():%Y-%m-%d}.log"
    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s %(levelname)s %(name)s: %(message)s",
        handlers=[logging.StreamHandler(), logging.FileHandler(log_file, encoding="utf-8")],
    )
    return log_file


def run_export() -> None:
    """Step 1: load new and changed Service Requests from the bulk export into Bronze."""
    from extraction.run import main as extraction_main

    extraction_main(["export"])


def run_dbt(target: str) -> None:
    """Step 2: build every seed and model and run every test with dbt, in dependency order."""
    from dbt.cli.main import dbtRunner

    result = dbtRunner().invoke([
        "build",
        "--target", target,
        "--project-dir", str(DBT_DIR),
        "--profiles-dir", str(DBT_DIR),
    ])

    # Count the results by status (success, pass, warn, error, fail, skipped)
    nodes = list(result.result) if result.result is not None else []
    counts = Counter(str(node.status) for node in nodes)
    if counts:
        log.info("dbt results: %s", ", ".join(f"{status}={n}" for status, n in sorted(counts.items())))
    for node in nodes:
        if str(node.status) in ("warn", "error", "fail", "skipped"):
            log.warning("dbt %s: %s", node.status, node.node.name)

    if not result.success:
        # result.exception is set when dbt itself could not run (for example, no connection)
        raise RuntimeError(f"dbt build failed: {result.exception or 'see the failed nodes above'}")


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description="Run the Winnipeg 311 pipeline.")
    parser.add_argument("--skip-export", action="store_true",
                        help="do not load new data; rebuild Silver and Gold from Bronze as it is")
    parser.add_argument("--target", default="prod", choices=["prod", "dev"],
                        help="dbt target: prod builds silver and gold (default), dev builds dbt_silver and dbt_gold")
    args = parser.parse_args(argv)

    # The same settings the Python code and dbt read (POSTGRES_*, SOCRATA_*)
    load_dotenv(PROJECT_DIR / ".env")
    log_file = setup_logging()
    log.info("Pipeline started (target %s); log file %s", args.target, log_file)

    steps = []
    if not args.skip_export:
        steps.append(("export to Bronze", run_export))
    steps.append((f"dbt build --target {args.target}", lambda: run_dbt(args.target)))

    started = time.monotonic()
    for name, step in steps:
        log.info("Step: %s", name)
        step_started = time.monotonic()
        try:
            step()
        except BaseException as error:
            log.error("Step failed: %s (%s). Pipeline stopped after %.0f s.",
                      name, error, time.monotonic() - started)
            return 1
        log.info("Step done: %s in %.0f s", name, time.monotonic() - step_started)

    log.info("Pipeline finished in %.0f s", time.monotonic() - started)
    return 0


if __name__ == "__main__":
    sys.exit(main())
