-- Bronze layer: raw 311 Service Requests, stored exactly as the API returns them.
-- Every column from the API is TEXT. Cleaning and typing happen later, in Silver.
-- Safe to run many times: every statement uses IF NOT EXISTS.

CREATE SCHEMA IF NOT EXISTS bronze;

-- One row per load run: a backfill year or a daily incremental run.
CREATE TABLE IF NOT EXISTS bronze.load_log (
    batch_id               BIGSERIAL PRIMARY KEY,
    mode                   TEXT        NOT NULL CHECK (mode IN ('export', 'backfill', 'incremental')),
    window_field           TEXT        NOT NULL,  -- open_date (export, backfill) or :updated_at (incremental)
    window_start           TEXT        NOT NULL,  -- start of the window, as sent to the API
    window_end             TEXT,                  -- end of the window (backfill only)
    status                 TEXT        NOT NULL DEFAULT 'running'
                                       CHECK (status IN ('running', 'success', 'failed')),
    started_at             TIMESTAMPTZ NOT NULL DEFAULT now(),
    finished_at            TIMESTAMPTZ,
    rows_received          BIGINT,                -- rows the API sent
    rows_inserted          BIGINT,                -- new rows or new versions written to Bronze
    max_source_updated_at  TIMESTAMPTZ,           -- newest :updated_at seen; used as the watermark
    error                  TEXT
);

-- Raw records from the API or the bulk export. A row is only added when its values are
-- new, so the daily rewrite of about 118,000 unchanged open requests does not create
-- duplicates, and the same record from both sources is stored once.
CREATE TABLE IF NOT EXISTS bronze.service_requests_raw (
    raw_id             BIGSERIAL PRIMARY KEY,
    source             TEXT NOT NULL CHECK (source IN ('api', 'export')),  -- where the raw text came from

    -- Portal system fields (API only; NULL for rows from the bulk export)
    source_row_id      TEXT,   -- :id
    source_created_at  TEXT,   -- :created_at
    source_updated_at  TEXT,   -- :updated_at

    -- The 12 dataset columns, as text exactly as the source sent it,
    -- except interaction_id, whose thousands separators are removed (it is part of the key)
    case_id            TEXT NOT NULL,
    interaction_id     TEXT NOT NULL,
    channel_type       TEXT,
    subject            TEXT,
    reason             TEXT,
    type               TEXT,
    open_date          TEXT,
    closed_date        TEXT,
    case_status        TEXT,
    neighbourhood      TEXT,
    ward               TEXT,
    geometry           TEXT,   -- GeoJSON, kept as text

    -- Load metadata
    row_hash           TEXT        NOT NULL,  -- MD5 of the 12 dataset columns in canonical form
    batch_id           BIGINT      NOT NULL REFERENCES bronze.load_log (batch_id),
    loaded_at          TIMESTAMPTZ NOT NULL DEFAULT now(),

    -- One row per version of each interaction
    CONSTRAINT uq_service_requests_raw_version UNIQUE (case_id, interaction_id, row_hash)
);

-- Silver will look up the latest version of each case
CREATE INDEX IF NOT EXISTS ix_service_requests_raw_case
    ON bronze.service_requests_raw (case_id, interaction_id, loaded_at);
