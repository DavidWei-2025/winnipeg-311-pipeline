"""A small client for the Winnipeg Open Data API (Socrata SODA 2.1)."""

import logging
import time
from collections.abc import Iterator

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
