"""Write API records into the Bronze tables in PostgreSQL."""

import logging
from collections.abc import Iterable
from datetime import datetime
from pathlib import Path

import psycopg
from psycopg import sql

from .records import BRONZE_COLUMNS, to_row
from .settings import Settings

log = logging.getLogger(__name__)

SCHEMA_FILE = Path(__file__).resolve().parent.parent / "sql" / "bronze" / "001_create_bronze.sql"


def connect(settings: Settings) -> psycopg.Connection:
    """Open a connection. Autocommit is on; each load step opens its own transaction."""
    return psycopg.connect(
        host=settings.postgres_host,
        port=settings.postgres_port,
        dbname=settings.postgres_db,
        user=settings.postgres_user,
        password=settings.postgres_password,
        autocommit=True,
    )


def create_tables(conn: psycopg.Connection) -> None:
    """Create the Bronze schema and tables if they do not exist yet."""
    conn.execute(SCHEMA_FILE.read_text(encoding="utf-8"))


def start_batch(conn, mode: str, window_field: str, window_start: str, window_end: str | None) -> int:
    """Record that a load run has started and return its batch_id."""
    row = conn.execute(
        """
        INSERT INTO bronze.load_log (mode, window_field, window_start, window_end)
        VALUES (%s, %s, %s, %s)
        RETURNING batch_id
        """,
        (mode, window_field, window_start, window_end),
    ).fetchone()
    return row[0]


def finish_batch(conn, batch_id: int, received: int, inserted: int, max_updated: str | None) -> None:
    """Mark a load run as successful and store its row counts and watermark."""
    conn.execute(
        """
        UPDATE bronze.load_log
        SET status = 'success', finished_at = now(),
            rows_received = %s, rows_inserted = %s,
            max_source_updated_at = %s::timestamptz
        WHERE batch_id = %s
        """,
        (received, inserted, max_updated, batch_id),
    )


def fail_batch(conn, batch_id: int, error: BaseException) -> None:
    """Mark a load run as failed and keep the error message."""
    conn.execute(
        """
        UPDATE bronze.load_log
        SET status = 'failed', finished_at = now(), error = %s
        WHERE batch_id = %s
        """,
        (f"{type(error).__name__}: {error}"[:2000], batch_id),
    )


def load_pages(conn, batch_id: int, pages: Iterable[list[dict]],
               source: str = "api") -> tuple[int, int, str | None]:
    """Load all pages of one run in a single transaction: all rows, or none.

    Rows are first copied into a temporary staging table (fast), then only the rows
    that are not in Bronze yet are inserted. A row whose (case_id, interaction_id,
    row_hash) is already stored is skipped, so re-running a load never creates
    duplicates, and a daily full snapshot stores only what changed.

    Returns (rows received, rows inserted, newest :updated_at seen).
    """
    columns = sql.SQL(", ").join(map(sql.Identifier, BRONZE_COLUMNS))
    received = 0
    max_updated = None  # ISO text in the same format for every row, so text comparison works
    updated_index = BRONZE_COLUMNS.index("source_updated_at")

    with conn.transaction():
        with conn.cursor() as cur:
            # Empty copy of the Bronze columns; dropped automatically at commit
            cur.execute(sql.SQL(
                "CREATE TEMP TABLE stage ON COMMIT DROP AS "
                "SELECT {cols} FROM bronze.service_requests_raw WITH NO DATA"
            ).format(cols=columns))

            # COPY is the fastest way to send many rows to PostgreSQL
            with cur.copy(sql.SQL("COPY stage ({cols}) FROM STDIN").format(cols=columns)) as copy:
                for page in pages:
                    for record in page:
                        row = to_row(record, source)
                        copy.write_row(row)
                        received += 1
                        updated = row[updated_index]
                        if updated and (max_updated is None or updated > max_updated):
                            max_updated = updated

            # Table statistics let PostgreSQL pick a fast plan for the comparison below
            cur.execute("ANALYZE stage")

            # Keep only rows that are new or have changed. On a daily snapshot almost every
            # row is already stored, so the stage is compared with Bronze in one pass
            # (an anti-join) instead of checking the unique key row by row.
            # ON CONFLICT is a safety net for duplicate rows inside the stage itself.
            cur.execute(sql.SQL(
                "INSERT INTO bronze.service_requests_raw ({cols}, batch_id) "
                "SELECT {s_cols}, %s FROM stage AS s "
                "WHERE NOT EXISTS ("
                "  SELECT 1 FROM bronze.service_requests_raw AS r "
                "  WHERE r.case_id = s.case_id "
                "    AND r.interaction_id = s.interaction_id "
                "    AND r.row_hash = s.row_hash) "
                "ON CONFLICT (case_id, interaction_id, row_hash) DO NOTHING"
            ).format(cols=columns,
                     s_cols=sql.SQL(", ").join(sql.Identifier("s", c) for c in BRONZE_COLUMNS)),
                (batch_id,))
            inserted = cur.rowcount

    return received, inserted, max_updated


def watermark(conn) -> datetime | None:
    """Newest :updated_at from any successful run, or None if nothing has been loaded."""
    row = conn.execute(
        "SELECT max(max_source_updated_at) FROM bronze.load_log WHERE status = 'success'"
    ).fetchone()
    return row[0]
