-- Gold layer: a star schema for reports (Power BI) plus small summary tables.
-- Built from Silver on every run. Safe to run many times: every statement uses IF NOT EXISTS.
--
--   dim_date ─┐
--   dim_service ─┼── fact_cases (one row per case)
--   dim_channel ─┤
--   dim_location ┘
--
-- Dimension keys are plain integers, which Power BI joins fastest. They are rebuilt with
-- the fact table on every run, so they only need to be consistent within one build.

CREATE SCHEMA IF NOT EXISTS gold;

-- One row per calendar day, from 2019-01-01 to the end of next year
CREATE TABLE IF NOT EXISTS gold.dim_date (
    date_key        INTEGER PRIMARY KEY,   -- yyyymmdd, for example 20261225
    date            DATE    NOT NULL UNIQUE,
    year            INTEGER NOT NULL,
    quarter         INTEGER NOT NULL,
    month           INTEGER NOT NULL,
    month_name      TEXT    NOT NULL,      -- 'Jan', 'Feb', ...
    month_start     DATE    NOT NULL,
    iso_week        INTEGER NOT NULL,
    day_of_week     INTEGER NOT NULL,      -- 1 = Monday ... 7 = Sunday
    day_name        TEXT    NOT NULL,      -- 'Mon', 'Tue', ...
    is_weekend      BOOLEAN NOT NULL,
    winter_season   TEXT                   -- '2025-26' for Nov 2025 to Apr 2026; NULL from May to Oct
);

-- One row per (department, request type), with the mapping results from Silver
CREATE TABLE IF NOT EXISTS gold.dim_service (
    service_key     INTEGER PRIMARY KEY,
    department      TEXT    NOT NULL,
    request_type    TEXT    NOT NULL,
    service_group   TEXT    NOT NULL,
    request_kind    TEXT    NOT NULL,
    is_winter       BOOLEAN NOT NULL,
    winter_group    TEXT,
    UNIQUE (department, request_type)
);

-- One row per channel
CREATE TABLE IF NOT EXISTS gold.dim_channel (
    channel_key     INTEGER PRIMARY KEY,
    channel_type    TEXT    NOT NULL UNIQUE,
    channel_group   TEXT    NOT NULL
);

-- One row per (neighbourhood, ward); 'Unknown' when the case has no location
CREATE TABLE IF NOT EXISTS gold.dim_location (
    location_key    INTEGER PRIMARY KEY,
    neighbourhood   TEXT    NOT NULL,
    ward            TEXT    NOT NULL,
    UNIQUE (neighbourhood, ward)
);

-- One row per case
CREATE TABLE IF NOT EXISTS gold.fact_cases (
    case_id            TEXT        NOT NULL,
    open_date_key      INTEGER     NOT NULL,  -- Winnipeg local date
    close_date_key     INTEGER,               -- NULL while open
    service_key        INTEGER     NOT NULL,
    channel_key        INTEGER     NOT NULL,  -- channel of the first report
    location_key       INTEGER     NOT NULL,
    case_status        TEXT        NOT NULL,
    status_group       TEXT        NOT NULL,  -- 'Open', 'Closed' or 'Handled at first contact'
    is_open            BOOLEAN     NOT NULL,
    open_at            TIMESTAMPTZ NOT NULL,
    closed_at          TIMESTAMPTZ,
    days_to_close      NUMERIC(10, 2),        -- closed cases only
    days_open          NUMERIC(10, 2),        -- open cases only: age at build time
    age_bucket         TEXT,                  -- open cases only: '0-7 days', '8-30 days', ...
    age_bucket_order   INTEGER,               -- open cases only: 1 to 5, for sorting in reports
    interaction_count  INTEGER     NOT NULL,  -- how many times the problem was reported
    longitude          DOUBLE PRECISION,
    latitude           DOUBLE PRECISION,
    PRIMARY KEY (case_id)
);

-- Add the age columns to a fact table that was created before they existed.
-- CREATE TABLE IF NOT EXISTS skips a table that is already there, so it cannot add them.
ALTER TABLE gold.fact_cases ADD COLUMN IF NOT EXISTS age_bucket       TEXT;
ALTER TABLE gold.fact_cases ADD COLUMN IF NOT EXISTS age_bucket_order INTEGER;

-- Monthly volumes and time to close, by service group and request kind.
-- Small enough for any tool; medians and 90th percentiles are computed here because
-- they cannot be added up from smaller groups.
CREATE TABLE IF NOT EXISTS gold.monthly_service_summary (
    month_start          DATE    NOT NULL,
    service_group        TEXT    NOT NULL,
    request_kind         TEXT    NOT NULL,
    is_winter            BOOLEAN NOT NULL,
    cases                INTEGER NOT NULL,
    interactions         INTEGER NOT NULL,
    closed_cases         INTEGER NOT NULL,   -- status Closed (not 'Handled at first contact')
    still_open           INTEGER NOT NULL,
    median_days_to_close NUMERIC(10, 2),     -- over closed_cases
    p90_days_to_close    NUMERIC(10, 2),
    PRIMARY KEY (month_start, service_group, request_kind)
);

-- Open cases at build time, by service group, department and age
CREATE TABLE IF NOT EXISTS gold.open_backlog (
    as_of            TIMESTAMPTZ NOT NULL,
    service_group    TEXT        NOT NULL,
    department       TEXT        NOT NULL,
    age_bucket       TEXT        NOT NULL,   -- '0-7 days', '8-30 days', ...
    age_bucket_order INTEGER     NOT NULL,   -- for sorting the buckets in reports
    open_cases       INTEGER     NOT NULL,
    oldest_open_at   TIMESTAMPTZ NOT NULL,
    PRIMARY KEY (service_group, department, age_bucket)
);
