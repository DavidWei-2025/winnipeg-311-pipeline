-- Rebuild gold.fact_cases from silver.cases and the dimension tables.

SET LOCAL work_mem = '512MB';

-- Drop the key, load, then build it once at the end (faster for 3 million rows)
ALTER TABLE gold.fact_cases DROP CONSTRAINT IF EXISTS fact_cases_pkey;
DROP INDEX IF EXISTS gold.ix_fact_cases_open_date;
DROP INDEX IF EXISTS gold.ix_fact_cases_service;

TRUNCATE gold.fact_cases;

INSERT INTO gold.fact_cases (
    case_id, open_date_key, close_date_key, service_key, channel_key, location_key,
    case_status, status_group, is_open, open_at, closed_at, days_to_close, days_open,
    interaction_count, longitude, latitude
)
SELECT c.case_id,
       to_char(c.open_at AT TIME ZONE 'America/Winnipeg', 'YYYYMMDD')::integer,
       to_char(c.closed_at AT TIME ZONE 'America/Winnipeg', 'YYYYMMDD')::integer,
       s.service_key,
       ch.channel_key,
       l.location_key,
       coalesce(c.case_status, 'Unknown'),
       CASE
           WHEN c.case_status IN ('Open', 'In-Progress') THEN 'Open'
           WHEN c.case_status = 'NA'                     THEN 'Handled at first contact'
           ELSE 'Closed'
       END,
       c.case_status IN ('Open', 'In-Progress'),
       c.open_at,
       c.closed_at,
       c.days_to_close,
       CASE WHEN c.case_status IN ('Open', 'In-Progress')
            THEN round((extract(epoch FROM now() - c.open_at) / 86400)::numeric, 2)
       END,
       c.interaction_count,
       c.longitude,
       c.latitude
FROM silver.cases c
JOIN gold.dim_service s
  ON s.department = coalesce(c.reason, '') AND s.request_type = coalesce(c.type_clean, '')
JOIN gold.dim_channel ch
  ON ch.channel_type = coalesce(c.first_channel_type, '')
JOIN gold.dim_location l
  ON l.neighbourhood = coalesce(c.neighbourhood, 'Unknown') AND l.ward = coalesce(c.ward, 'Unknown')
WHERE c.open_at IS NOT NULL;

ALTER TABLE gold.fact_cases ADD CONSTRAINT fact_cases_pkey PRIMARY KEY (case_id);
CREATE INDEX ix_fact_cases_open_date ON gold.fact_cases (open_date_key);
CREATE INDEX ix_fact_cases_service   ON gold.fact_cases (service_key);

ANALYZE gold.fact_cases;
