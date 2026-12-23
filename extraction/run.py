"""Load 311 Service Requests into Bronze.

Usage (from the project folder):

    python -m extraction.run backfill                     # every year from BACKFILL_START_YEAR to this year
    python -m extraction.run backfill --year 2025         # one year only (safe to re-run)
    python -m extraction.run backfill --year 2025 --max-pages 1   # quick test: first page only
    python -m extraction.run incremental                  # rows added or changed since the last run
"""

import argparse
import itertools
import logging
import sys
from datetime import date, timedelta, timezone

from . import bronze
from .api import SodaClient
from .records import API_SELECT
from .settings import load_settings

log = logging.getLogger("extraction")

SERVICE_REQUESTS = "subject = 'Service Request'"


def run_one(conn, mode, window_field, start, end, pages, max_pages):
    """Run one load: log it, load every page in one transaction, and record the result."""
    batch_id = bronze.start_batch(conn, mode, window_field, start, end)
    log.info("Batch %d: %s, %s from %s to %s", batch_id, mode, window_field, start, end or "now")
    if max_pages is not None:
        pages = itertools.islice(pages, max_pages)  # for quick tests: stop after N pages in total
    try:
        received, inserted, max_updated = bronze.load_pages(conn, batch_id, pages)
    except BaseException as error:
        # The load transaction has rolled back; record the failure, then stop loudly
        bronze.fail_batch(conn, batch_id, error)
        log.error("Batch %d failed: %s", batch_id, error)
        raise
    bronze.finish_batch(conn, batch_id, received, inserted, max_updated)
    log.info("Batch %d done: %d rows received, %d new or changed rows stored",
             batch_id, received, inserted)


def month_windows(year):
    """The 12 months of a year as (start, end) pairs, for example ('2025-01-01T00:00:00', '2025-02-01T00:00:00')."""
    starts = [f"{year}-{month:02d}-01T00:00:00" for month in range(1, 13)]
    ends = starts[1:] + [f"{year + 1}-01-01T00:00:00"]
    return list(zip(starts, ends))


def year_pages(client, settings, year):
    """Yield the pages of one year, querying one month at a time.

    A query over a whole year makes the server filter and sort a very large set,
    and a single page could take more than 5 minutes. One month (about 35,000 rows)
    usually fits in one page and returns much faster.
    """
    for start, end in month_windows(year):
        log.info("Month %s", start[:7])
        where = f"{SERVICE_REQUESTS} AND open_date >= '{start}' AND open_date < '{end}'"
        yield from client.pages(API_SELECT, where, settings.page_size)


def backfill(conn, client, settings, years, max_pages):
    """Load one batch per year (one transaction and one load_log row per year)."""
    for year in years:
        start = f"{year}-01-01T00:00:00"
        end = f"{year + 1}-01-01T00:00:00"
        pages = year_pages(client, settings, year)
        run_one(conn, "backfill", "open_date", start, end, pages, max_pages)


def incremental(conn, client, settings, overlap_days, max_pages):
    """Load rows whose :updated_at is newer than the last successful run, minus an overlap."""
    last = bronze.watermark(conn)
    if last is None:
        sys.exit("No successful load found. Run a backfill first.")
    # The overlap catches rows that arrived late; unchanged rows are skipped by the row hash
    since = (last - timedelta(days=overlap_days)).astimezone(timezone.utc)
    start = since.strftime("%Y-%m-%dT%H:%M:%S.000Z")
    where = f"{SERVICE_REQUESTS} AND :updated_at > '{start}'"
    pages = client.pages(API_SELECT, where, settings.page_size)
    run_one(conn, "incremental", ":updated_at", start, None, pages, max_pages)


def main(argv=None):
    parser = argparse.ArgumentParser(description="Load 311 Service Requests into Bronze.")
    sub = parser.add_subparsers(dest="mode", required=True)

    p_back = sub.add_parser("backfill", help="load whole years by open date")
    p_back.add_argument("--year", type=int, help="load only this year")
    p_back.add_argument("--start-year", type=int, help="first year (default: BACKFILL_START_YEAR)")
    p_back.add_argument("--end-year", type=int, help="last year (default: this year)")
    p_back.add_argument("--max-pages", type=int, help="stop after this many pages (for testing)")

    p_inc = sub.add_parser("incremental", help="load rows changed since the last run")
    p_inc.add_argument("--overlap-days", type=int, default=2, help="days to re-check (default: 2)")
    p_inc.add_argument("--max-pages", type=int, help="stop after this many pages (for testing)")

    args = parser.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")

    settings = load_settings()
    client = SodaClient(settings.api_url, settings.app_token)
    with bronze.connect(settings) as conn:
        bronze.create_tables(conn)
        if args.mode == "backfill":
            if args.year:
                years = [args.year]
            else:
                first = args.start_year or settings.backfill_start_year
                last = args.end_year or date.today().year
                years = range(first, last + 1)
            backfill(conn, client, settings, years, args.max_pages)
        else:
            incremental(conn, client, settings, args.overlap_days, args.max_pages)


if __name__ == "__main__":
    main()