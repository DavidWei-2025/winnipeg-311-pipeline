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

-- One row per case. Profiling on Dec 24, 2026 showed that every interaction of a case
-- carries the same type, reason, status, open date and closed date. Only the channel and
-- the location differ: several people can report the same problem (for example a water
-- main break), and each report is linked to one case as a new interaction.
CREATE TABLE IF NOT EXISTS silver.cases (
    case_id               TEXT        NOT NULL,

    -- The same for every interaction of the case
    subject               TEXT,
    reason                TEXT,
    type                  TEXT,
    type_clean            TEXT,
    is_vof                BOOLEAN     NOT NULL,
    case_status           TEXT,
    open_at               TIMESTAMPTZ,
    closed_at             TIMESTAMPTZ,
    days_to_close         NUMERIC(10, 2),

    -- From the first interaction (lowest interaction_id): the original report
    first_interaction_id  TEXT        NOT NULL,
    first_channel_type    TEXT,

    -- From the first interaction that has a location (or the first one, if none has)
    neighbourhood         TEXT,
    ward                  TEXT,
    longitude             DOUBLE PRECISION,
    latitude              DOUBLE PRECISION,

    -- How many times the problem was reported, from how many places and channels
    interaction_count     INTEGER     NOT NULL,
    location_count        INTEGER     NOT NULL,  -- distinct points; 0 when no report has one
    channel_count         INTEGER     NOT NULL,  -- distinct channel types

    built_at              TIMESTAMPTZ NOT NULL DEFAULT now(),

    PRIMARY KEY (case_id)
);

CREATE INDEX IF NOT EXISTS ix_cases_open_at ON silver.cases (open_at);
CREATE INDEX IF NOT EXISTS ix_cases_type    ON silver.cases (type_clean);

-- Mapping rules, loaded from the CSV files in mappings/ on every build.
-- Each rule is a case-insensitive regular expression; for each value the rule with the
-- lowest priority number that matches wins. The last rule of each file matches everything.
CREATE TABLE IF NOT EXISTS silver.type_rules (
    priority       INTEGER PRIMARY KEY,
    reason         TEXT,              -- only apply to this department; NULL = any department
    pattern        TEXT    NOT NULL,
    service_group  TEXT    NOT NULL,
    is_winter      BOOLEAN NOT NULL
);

CREATE TABLE IF NOT EXISTS silver.winter_rules (
    priority       INTEGER PRIMARY KEY,
    pattern        TEXT    NOT NULL,
    winter_group   TEXT    NOT NULL
);

CREATE TABLE IF NOT EXISTS silver.kind_rules (
    priority       INTEGER PRIMARY KEY,
    pattern        TEXT    NOT NULL,
    request_kind   TEXT    NOT NULL
);

CREATE TABLE IF NOT EXISTS silver.channel_rules (
    priority       INTEGER PRIMARY KEY,
    pattern        TEXT    NOT NULL,
    channel_group  TEXT    NOT NULL
);

-- The result of the rules: one row per (department, type) and one row per channel
CREATE TABLE IF NOT EXISTS silver.type_map (
    reason              TEXT    NOT NULL,
    type_clean          TEXT    NOT NULL,
    service_group       TEXT    NOT NULL,
    is_winter           BOOLEAN NOT NULL,
    winter_group        TEXT,            -- only for winter types
    request_kind        TEXT    NOT NULL,
    type_rule_priority  INTEGER NOT NULL, -- which rule matched, to explain the result
    PRIMARY KEY (reason, type_clean)
);

CREATE TABLE IF NOT EXISTS silver.channel_map (
    channel_type   TEXT PRIMARY KEY,
    channel_group  TEXT NOT NULL
);
