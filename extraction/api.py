"""A small client for the Winnipeg Open Data API (Socrata SODA 2.1)."""

import codecs
import csv
import logging
import time
from collections.abc import Iterator
from datetime import datetime, timedelta

from .records import EXPORT_HEADERS

import requests

log = logging.getLogger(__name__)

# Temporary problems worth retrying: too many requests, or a server error
RETRY_STATUS = {429, 500, 502, 503, 504}


class SodaClient:
    def __init__(self, url: str, app_token: str | None = None, timeout: int = 300, retries: int = 4):
        self.url = url
        self.timeout = timeout    # seconds to wait for one response
        self.retries = retries    # attempts per request before giving up
        self.session = requests.Session()  # reuses the connection between pages
        if app_token:
            # The app token identifies this project and gives it its own request limit
            self.session.headers["X-App-Token"] = app_token

    def get(self, params: dict) -> list[dict]:
        """Send one query and return the records. Retry timeouts and temporary server errors."""
        for attempt in range(1, self.retries + 1):
            try:
                response = self.session.get(self.url, params=params, timeout=self.timeout)
            except (requests.Timeout, requests.ConnectionError) as error:
                problem = f"{type(error).__name__}: {error}"
            else:
                if response.status_code not in RETRY_STATUS:
                    # A 400 or 403 means the query or token is wrong: retrying will not help
                    response.raise_for_status()
                    return response.json()
                problem = f"HTTP {response.status_code}"

            if attempt == self.retries:
                raise RuntimeError(f"API request failed after {self.retries} attempts: {problem}")
            wait = 15 * attempt  # 15 s, 30 s, 45 s, ...
            log.warning("Attempt %d failed (%s). Retrying in %d s.", attempt, problem, wait)
            time.sleep(wait)
        raise AssertionError("unreachable")

    def pages(self, select: str, where: str, page_size: int,
              max_pages: int | None = None) -> Iterator[list[dict]]:
        """Yield the query results one page at a time.

        Rows are ordered by the portal's row id (:id), so each page continues
        exactly where the previous one stopped.
        """
        offset = 0
        page = 0
        while True:
            rows = self.get({
                "$select": select,
                "$where": where,
                "$order": ":id",
                "$limit": page_size,
                "$offset": offset,
            })
            if not rows:
                return
            page += 1
            log.info("Page %d: %d rows (offset %d)", page, len(rows), offset)
            yield rows
            # A short page means there is nothing left
            if len(rows) < page_size or (max_pages is not None and page >= max_pages):
                return
            offset += page_size

    def window_pages(self, select: str, base_where: str, field: str,
                     start: datetime, end: datetime, time_format: str, page_size: int,
                     min_span: timedelta = timedelta(minutes=1)) -> Iterator[list[dict]]:
        """Yield all rows whose `field` is in [start, end), without sorting.

        Sorting on the server is slow (about 9 times slower in a test on one month),
        so this asks for one unsorted page. If the page is not full, it already holds
        every row in the window. If it is full, the window is split in two halves and
        each half is fetched the same way. Only a window shorter than `min_span` that
        is still full falls back to sorted paging, so no rows are ever missed.
        """
        where = (f"{base_where} AND {field} >= '{start.strftime(time_format)}' "
                 f"AND {field} < '{end.strftime(time_format)}'")
        rows = self.get({"$select": select, "$where": where, "$limit": page_size})

        if len(rows) < page_size:
            # Not full: this is every row in the window
            log.info("%s to %s: %d rows", start.strftime(time_format), end.strftime(time_format), len(rows))
            if rows:
                yield rows
            return

        if end - start <= min_span:
            # Too many rows in a very short time: use sorted paging for this small window
            log.warning("%s to %s still has %d+ rows; using sorted paging",
                        start.strftime(time_format), end.strftime(time_format), page_size)
            yield from self.pages(select, where, page_size)
            return

        # Full page: split the window in two and fetch each half
        middle = (start + (end - start) / 2).replace(microsecond=0)
        log.info("%s to %s has %d+ rows; splitting at %s",
                 start.strftime(time_format), end.strftime(time_format), page_size,
                 middle.strftime(time_format))
        yield from self.window_pages(select, base_where, field, start, middle, time_format, page_size, min_span)
        yield from self.window_pages(select, base_where, field, middle, end, time_format, page_size, min_span)


def _text_lines(response, chunk_bytes: int = 1 << 20) -> Iterator[str]:
    """Yield the response body as text lines (line endings kept), as the bytes arrive."""
    decoder = codecs.getincrementaldecoder("utf-8-sig")()  # utf-8-sig drops the byte order mark
    rest = ""
    for chunk in response.iter_content(chunk_size=chunk_bytes):
        lines = (rest + decoder.decode(chunk)).splitlines(keepends=True)
        # The last piece may be an unfinished line: keep it for the next chunk
        rest = lines.pop() if lines and not lines[-1].endswith(("\n", "\r")) else ""
        yield from lines
    rest += decoder.decode(b"", final=True)
    if rest:
        yield rest


def export_pages(export_url: str, query: str, keep, app_token: str | None = None,
                 chunk_size: int = 10000, timeout: int = 300) -> Iterator[list[dict]]:
    """Stream the bulk CSV export and yield records (API field names) in chunks.

    The bulk export is about 580 times faster than the query API (22,000 rows per
    second against 38 in a test). `query` filters rows on the server; `keep(record)`
    filters again locally, so the result is correct even if the server ignores the query.
    The file is read as it arrives and never saved to disk.
    """
    headers = {"X-App-Token": app_token} if app_token else {}
    params = {"accessType": "DOWNLOAD", "query": query}
    with requests.get(export_url, params=params, headers=headers, stream=True, timeout=timeout) as response:
        response.raise_for_status()
        reader = csv.reader(_text_lines(response))  # handles commas and line breaks inside quotes

        header = next(reader)
        missing = set(EXPORT_HEADERS) - set(header)
        if missing:
            raise ValueError(f"Bulk export is missing columns: {sorted(missing)}")
        positions = {EXPORT_HEADERS[name]: index for index, name in enumerate(header) if name in EXPORT_HEADERS}

        chunk, read, kept = [], 0, 0
        for values in reader:
            if not values:
                continue  # a blank line (for example "\r" and "\n" split across two chunks)
            read += 1
            record = {column: values[index] for column, index in positions.items()}
            if keep(record):
                chunk.append(record)
                kept += 1
            if len(chunk) >= chunk_size:
                yield chunk
                chunk = []
            if read % 500_000 == 0:
                log.info("Export: %d rows read, %d kept", read, kept)
        if chunk:
            yield chunk
        log.info("Export finished: %d rows read, %d kept", read, kept)
