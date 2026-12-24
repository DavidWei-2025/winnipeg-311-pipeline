-- Silver layer: clean, typed 311 Service Requests, ready for analysis.
-- Built from Bronze, which keeps every version of every row as raw text.
-- Safe to run many times: every statement uses IF NOT EXISTS.

CREATE SCHEMA IF NOT EXISTS silver;

-- One row per interaction (case_id + interaction_id), using its latest version in Bronze.
-- A case can have several interactions (for example a follow-up call).
-- A table with one row per case will be built on top of this one.
CREATE TABLE IF NOT EXISTS silver.interactions (
    case_id            TEXT        NOT NULL,
    interaction_id     TEXT        NOT NULL,

    -- Descriptive columns, trimmed; empty text is stored as NULL
    channel_type       TEXT,
    subject            TEXT,
    reason             TEXT,
    type               TEXT,       -- the type as published, for example 'Pothole_VOF'
    type_clean         TEXT,       -- the same type with the '_VOF' suffix removed
    is_vof             BOOLEAN     NOT NULL,  -- true when the published type ended in '_VOF'
    case_status        TEXT,       -- Open, In-Progress, Closed or NA (handled at first contact)
    neighbourhood      TEXT,
    ward               TEXT,

    -- Dates: the source gives Winnipeg local time; stored here as timestamptz
    open_at            TIMESTAMPTZ,
    closed_at          TIMESTAMPTZ,
    days_to_close      NUMERIC(10, 2),  -- closed_at - open_at in days; NULL while open

    -- Location, from the GeoJSON (API) or WKT (bulk export) text, rounded to 6 decimals
    longitude          DOUBLE PRECISION,
    latitude           DOUBLE PRECISION,

    -- Lineage: which Bronze row this came from
    raw_id             BIGINT      NOT NULL,
    batch_id           BIGINT      NOT NULL,
    source_loaded_at   TIMESTAMPTZ NOT NULL,
    version_count      INTEGER     NOT NULL,  -- how many versions of this interaction Bronze holds
    built_at           TIMESTAMPTZ NOT NULL DEFAULT now(),

    PRIMARY KEY (case_id, interaction_id)
);

CREATE INDEX IF NOT EXISTS ix_interactions_open_at ON silver.interactions (open_at);
CREATE INDEX IF NOT EXISTS ix_interactions_type    ON silver.interactions (type_clean);
