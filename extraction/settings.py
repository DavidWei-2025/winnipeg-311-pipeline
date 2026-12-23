"""Read settings from the .env file in the project folder."""

import os
from dataclasses import dataclass

from dotenv import load_dotenv


@dataclass(frozen=True)
class Settings:
    postgres_host: str
    postgres_port: int
    postgres_db: str
    postgres_user: str
    postgres_password: str
    api_url: str
    export_url: str
    app_token: str | None
    backfill_start_year: int
    page_size: int


def load_settings() -> Settings:
    """Load settings from environment variables (and the .env file, if present)."""
    load_dotenv()
    return Settings(
        postgres_host=os.getenv("POSTGRES_HOST", "localhost"),
        postgres_port=int(os.getenv("POSTGRES_PORT", "5432")),
        postgres_db=os.getenv("POSTGRES_DB", "winnipeg_311"),
        postgres_user=os.getenv("POSTGRES_USER", "postgres"),
        postgres_password=os.getenv("POSTGRES_PASSWORD", ""),
        api_url=os.getenv("SOCRATA_BASE_URL", "https://data.winnipeg.ca/resource/u7f6-5326.json"),
        export_url=os.getenv("SOCRATA_EXPORT_URL", "https://data.winnipeg.ca/api/v3/views/u7f6-5326/export.csv"),
        app_token=os.getenv("SOCRATA_APP_TOKEN") or None,
        backfill_start_year=int(os.getenv("BACKFILL_START_YEAR", "2019")),
        page_size=int(os.getenv("PAGE_SIZE", "50000")),
    )
