-- Rebuild silver.cases from silver.interactions (one row per case).
-- Runs after 002_load_interactions.sql, in the same transaction.

SET LOCAL work_mem = '512MB';

-- Drop the key and indexes, load, then build them once at the end
ALTER TABLE silver.cases DROP CONSTRAINT IF EXISTS cases_pkey;
DROP INDEX IF EXISTS silver.ix_cases_open_at;
DROP INDEX IF EXISTS silver.ix_cases_type;

TRUNCATE silver.cases;

INSERT INTO silver.cases (
    case_id, subject, reason, type, type_clean, is_vof,
    case_status, open_at, closed_at, days_to_close,
    first_interaction_id, first_channel_type,
    neighbourhood, ward, longitude, latitude,
    interaction_count, location_count, channel_count
)
WITH first_report AS (
    -- The first interaction of each case. interaction_id is a number stored as text,
    -- so sort by length first: '99' must come before '100'.
    SELECT DISTINCT ON (case_id) *
    FROM silver.interactions
    ORDER BY case_id, length(interaction_id), interaction_id
),
located_report AS (
    -- The first interaction that has a location (FALSE sorts before TRUE)
    SELECT DISTINCT ON (case_id) case_id, neighbourhood, ward, longitude, latitude
    FROM silver.interactions
    ORDER BY case_id, (longitude IS NULL), length(interaction_id), interaction_id
),
counts AS (
    SELECT case_id,
           count(*)                                                  AS interaction_count,
           count(DISTINCT longitude::text || ' ' || latitude::text)  AS location_count,
           count(DISTINCT channel_type)                              AS channel_count
    FROM silver.interactions
    GROUP BY case_id
)
SELECT f.case_id, f.subject, f.reason, f.type, f.type_clean, f.is_vof,
       f.case_status, f.open_at, f.closed_at, f.days_to_close,
       f.interaction_id, f.channel_type,
       l.neighbourhood, l.ward, l.longitude, l.latitude,
       c.interaction_count, c.location_count, c.channel_count
FROM first_report f
JOIN located_report l USING (case_id)
JOIN counts c         USING (case_id);

-- Build the primary key and indexes again (same definitions as in 001_create_silver.sql)
ALTER TABLE silver.cases ADD CONSTRAINT cases_pkey PRIMARY KEY (case_id);
CREATE INDEX ix_cases_open_at ON silver.cases (open_at);
CREATE INDEX ix_cases_type    ON silver.cases (type_clean);

ANALYZE silver.cases;
