-- Rebuild silver.interactions from Bronze.
-- A full rebuild (about 3.1 million rows) takes under a minute, and it is
-- simpler and safer than updating rows in place. The runner wraps this file in
-- one transaction, so readers see either the old table or the new one.

-- Give the sort that finds the latest version more memory, so it does not spill to disk.
-- SET LOCAL only lasts until the end of this transaction.
SET LOCAL work_mem = '512MB';

-- Loading 3 million rows into a table with indexes is slow, because every index is
-- updated row by row. Drop them, load, then build them once at the end.
ALTER TABLE silver.interactions DROP CONSTRAINT IF EXISTS interactions_pkey;
DROP INDEX IF EXISTS silver.ix_interactions_open_at;
DROP INDEX IF EXISTS silver.ix_interactions_type;

TRUNCATE silver.interactions;

INSERT INTO silver.interactions (
    case_id, interaction_id,
    channel_type, subject, reason, type, type_clean, is_vof,
    case_status, neighbourhood, ward,
    open_at, closed_at, days_to_close,
    longitude, latitude,
    raw_id, batch_id, source_loaded_at, version_count
)
WITH ranked AS (
    -- Number the versions of each interaction, newest first
    SELECT r.*,
           row_number() OVER w AS version_rank,
           count(*)     OVER (PARTITION BY r.case_id, r.interaction_id) AS version_count
    FROM bronze.service_requests_raw r
    WINDOW w AS (PARTITION BY r.case_id, r.interaction_id
                 ORDER BY r.loaded_at DESC, r.raw_id DESC)
),
latest AS (
    SELECT * FROM ranked WHERE version_rank = 1
),
parsed AS (
    SELECT l.*,
           -- Dates come as '2019-07-15T19:31:00.000' (API) or '2019 Jul 15 07:31:00 PM' (export).
           -- Both are Winnipeg local time.
           CASE
               WHEN nullif(trim(l.open_date), '') IS NULL THEN NULL
               WHEN l.open_date LIKE '%T%' THEN left(trim(l.open_date), 19)::timestamp
               ELSE to_timestamp(trim(l.open_date), 'YYYY Mon DD HH12:MI:SS AM')::timestamp
           END AS open_local,
           CASE
               WHEN nullif(trim(l.closed_date), '') IS NULL THEN NULL
               WHEN l.closed_date LIKE '%T%' THEN left(trim(l.closed_date), 19)::timestamp
               ELSE to_timestamp(trim(l.closed_date), 'YYYY Mon DD HH12:MI:SS AM')::timestamp
           END AS closed_local,
           -- Points come as GeoJSON text (API) or 'POINT (lon lat)' (export).
           -- Plain string functions are used instead of a regular expression: they are
           -- much faster, and this expression is evaluated several times per row.
           CASE
               WHEN l.geometry LIKE '{%' THEN (l.geometry::jsonb -> 'coordinates' ->> 0)::double precision
               ELSE split_part(btrim(split_part(split_part(l.geometry, '(', 2), ')', 1)), ' ', 1)::double precision
           END AS lon,
           CASE
               WHEN l.geometry LIKE '{%' THEN (l.geometry::jsonb -> 'coordinates' ->> 1)::double precision
               ELSE split_part(btrim(split_part(split_part(l.geometry, '(', 2), ')', 1)), ' ', 2)::double precision
           END AS lat
    FROM latest l
)
SELECT
    p.case_id,
    p.interaction_id,
    nullif(trim(p.channel_type), ''),
    nullif(trim(p.subject), ''),
    nullif(trim(p.reason), ''),
    nullif(trim(p.type), ''),
    nullif(regexp_replace(trim(p.type), '_vof$', '', 'i'), ''),
    coalesce(trim(p.type) ~* '_vof$', false),
    nullif(trim(p.case_status), ''),
    nullif(trim(p.neighbourhood), ''),
    nullif(trim(p.ward), ''),
    p.open_local   AT TIME ZONE 'America/Winnipeg',
    p.closed_local AT TIME ZONE 'America/Winnipeg',
    -- Real elapsed time, so a daylight-saving change in between is counted correctly
    round((extract(epoch FROM (p.closed_local AT TIME ZONE 'America/Winnipeg')
                            - (p.open_local   AT TIME ZONE 'America/Winnipeg')) / 86400)::numeric, 2),
    -- 262 rows hold the point (-103.49, 0.00): the origin (0, 0) of the City's map grid
    -- converted to longitude/latitude, which means "no location". Points outside
    -- Winnipeg are stored as NULL; Bronze still has the raw text.
    CASE WHEN p.lon BETWEEN -97.6 AND -96.8 AND p.lat BETWEEN 49.6 AND 50.1
         THEN round(p.lon::numeric, 6)::double precision END,
    CASE WHEN p.lon BETWEEN -97.6 AND -96.8 AND p.lat BETWEEN 49.6 AND 50.1
         THEN round(p.lat::numeric, 6)::double precision END,
    p.raw_id,
    p.batch_id,
    p.loaded_at,
    p.version_count
FROM parsed p;

-- Build the primary key and indexes again (same definitions as in 001_create_silver.sql)
ALTER TABLE silver.interactions ADD CONSTRAINT interactions_pkey PRIMARY KEY (case_id, interaction_id);
CREATE INDEX ix_interactions_open_at ON silver.interactions (open_at);
CREATE INDEX ix_interactions_type    ON silver.interactions (type_clean);

ANALYZE silver.interactions;
