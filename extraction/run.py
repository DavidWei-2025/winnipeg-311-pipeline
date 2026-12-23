"""Load 311 Service Requests into Bronze.

Usage (from the project folder):

    python -m extraction.run export                       # first load AND daily load: bulk export snapshot;
                                                          # only new or changed rows are stored
    python -m extraction.run incremental                  # fallback: query API by :updated_at (slow, about 40 rows/s)
    python -m extraction.run backfill --year 2025         # repair one year through the query API (slow)
    python -m extraction.run backfill --year 2025 --max-pages 1   # quick test: first page only
"""

import argparse
import itertools
import logging
import sys
from datetime import date, datetime, timedelta, timezone

from . import bronze
from .api import SodaClient, export_pages
from .records import API_SELECT
from .settings import load_settings

log = logging.getLogger("extraction")

SERVICE_REQUESTS = "subject = 'Service Request'"


def run_one(conn, mode, window_field, start, end, pages, max_pages, source="api", watermark=None):
    """Run one load: log it, load every page in one transaction, and record the result.

    `watermark` overrides the newest :updated_at seen; the bulk export has no
    :updated_at, so it passes the time the export started instead.
    """
    batch_id = bronze.start_batch(conn, mode, window_field, start, end)
    log.info("Batch %d: %s, %s from %s to %s", batch_id, mode, window_field, start, end or "now")
    if max_pages is not None:
        pages = itertools.islice(pages, max_pages)  # for quick tests: stop after N pages in total
    try:
        received, inserted, max_updated = bronze.load_pages(conn, batch_id, pages, source)
    except BaseException as error:
        # The load transaction has rolled back; record the failure, then stop loudly
        bronze.fail_batch(conn, batch_id, error)
        log.error("Batch %d failed: %s", batch_id, error)
        raise
    bronze.finish_batch(conn, batch_id, received, inserted, watermark or max_updated)
    log.info("Batch %d done: %d rows received, %d new or changed rows stored",
             batch_id, received, inserted)


# Text formats the API expects in a $where filter
OPEN_DATE_FORMAT = "%Y-%m-%dT%H:%M:%S"     # open_date has no time zone
UPDATED_AT_FORMAT = "%Y-%m-%dT%H:%M:%SZ"   # :updated_at is in UTC


def month_starts(year):
    """The first moment of each month of a year, plus the first moment of the next year."""
    return [datetime(year, month, 1) for month in range(1, 13)] + [datetime(year + 1, 1, 1)]


def year_pages(client, settings, year):
    """Yield the pages of one year, one month at a time (see SodaClient.window_pages)."""
    starts = month_starts(year)
    for start, end in zip(starts, starts[1:]):
        log.info("Month %s", start.strftime("%Y-%m"))
        yield from client.window_pages(API_SELECT, SERVICE_REQUESTS, "open_date",
                                       start, end, OPEN_DATE_FORMAT, settings.page_size)


def export(conn, settings, max_pages):
    """Load a snapshot of every Service Request since BACKFILL_START_YEAR from the bulk CSV export.

    Used for the first load and for the daily load. Downloading the snapshot takes a few
    minutes; only rows that are new or changed since the last load are stored.
    """
    first = f"{settings.backfill_start_year}-01-01T00:00:00"
    query = f"SELECT * WHERE {SERVICE_REQUESTS} AND open_date >= '{first}'"

    def keep(record):
        # Same filter, applied locally as a safety net. Both date formats start with the year.
        return (record["subject"] == "Service Request"
                and int(record["open_date"][:4]) >= settings.backfill_start_year)

    # The export is a snapshot taken now. The next incremental run starts from this time
    # (minus its overlap), so changes made during or after the download are not missed.
    started = datetime.now(timezone.utc).strftime(UPDATED_AT_FORMAT)
    pages = export_pages(settings.export_url, query, keep, settings.app_token)
    run_one(conn, "export", "open_date", first, None, pages, max_pages, source="export", watermark=started)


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
    # The overlap catches rows that arrived late; unchanged rows are skipped by the row hash.
    # Times are converted to UTC without a time zone, to match the "Z" format sent to the API.
    since = (last - timedelta(days=overlap_days)).astimezone(timezone.utc).replace(tzinfo=None, microsecond=0)
    until = datetime.now(timezone.utc).replace(tzinfo=None, microsecond=0) + timedelta(hours=1)
    pages = client.window_pages(API_SELECT, SERVICE_REQUESTS, ":updated_at",
                                since, until, UPDATED_AT_FORMAT, settings.page_size)
    run_one(conn, "incremental", ":updated_at", since.strftime(UPDATED_AT_FORMAT), None, pages, max_pages)


def main(argv=None):
    parser = argparse.ArgumentParser(description="Load 311 Service Requests into Bronze.")
    sub = parser.add_subparsers(dest="mode", required=True)

    p_exp = sub.add_parser("export", help="first and daily load from the bulk CSV export")
    p_exp.add_argument("--max-pages", type=int, help="stop after this many chunks of 10,000 rows (for testing)")

    p_back = sub.add_parser("backfill", help="load whole years through the query API (slow)")
    p_back.add_argument("--year", type=int, help="load only this year")
    p_back.add_argument("--start-year", type=int, help="first year (default: BACKFILL_START_YEAR)")
    p_back.add_argument("--end-year", type=int, help="last year (default: this year)")
    p_back.add_argument("--max-pages", type=int, help="stop after this many pages (for testing)")

    p_inc = sub.add_parser("incremental", help="fallback: rows changed since the last run, through the slow query API")
    p_inc.add_argument("--overlap-days", type=int, default=2, help="days to re-check (default: 2)")
    p_inc.add_argument("--max-pages", type=int, help="stop after this many pages (for testing)")

    args = parser.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")

    settings = load_settings()
    client = SodaClient(settings.api_url, settings.app_token)
    with bronze.connect(settings) as conn:
        bronze.create_tables(conn)
        if args.mode == "export":
            export(conn, settings, args.max_pages)
        elif args.mode == "backfill":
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
