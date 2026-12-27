-- Data quality checks for the Gold layer. Run after each Gold build.

-- 1. The fact table holds every Silver case once (expect equal counts)
SELECT
    (SELECT count(*) FROM silver.cases WHERE open_at IS NOT NULL) AS silver_cases,
    (SELECT count(*) FROM gold.fact_cases)                       AS fact_rows,
    (SELECT sum(interaction_count) FROM gold.fact_cases)         AS interactions;

-- 2. Every key in the fact table points to a dimension row (expect all 0)
SELECT
    count(*) FILTER (WHERE d.date_key IS NULL)                          AS missing_open_date,
    count(*) FILTER (WHERE f.close_date_key IS NOT NULL AND c.date_key IS NULL) AS missing_close_date,
    count(*) FILTER (WHERE s.service_key IS NULL)                       AS missing_service,
    count(*) FILTER (WHERE ch.channel_key IS NULL)                      AS missing_channel,
    count(*) FILTER (WHERE l.location_key IS NULL)                      AS missing_location
FROM gold.fact_cases f
LEFT JOIN gold.dim_date d      ON d.date_key = f.open_date_key
LEFT JOIN gold.dim_date c      ON c.date_key = f.close_date_key
LEFT JOIN gold.dim_service s   ON s.service_key = f.service_key
LEFT JOIN gold.dim_channel ch  ON ch.channel_key = f.channel_key
LEFT JOIN gold.dim_location l  ON l.location_key = f.location_key;

-- 3. Status groups (compare with profiling: Closed 67.0%, NA 28.6%, Open + In-Progress 4.5%)
SELECT status_group,
       count(*) AS cases,
       round(100.0 * count(*) / sum(count(*)) OVER (), 1) AS pct
FROM gold.fact_cases
GROUP BY status_group
ORDER BY cases DESC;

-- 4. The summary tables add up to the fact table (expect equal counts)
SELECT
    (SELECT sum(cases)      FROM gold.monthly_service_summary)  AS summary_cases,
    (SELECT count(*)        FROM gold.fact_cases)               AS fact_cases,
    (SELECT sum(open_cases) FROM gold.open_backlog)             AS backlog_cases,
    (SELECT count(*)        FROM gold.fact_cases WHERE is_open) AS open_cases;

-- 5. Age buckets: every open case has one, other cases have none (expect both 0),
--    and the buckets add up to the open cases
SELECT
    count(*) FILTER (WHERE is_open AND age_bucket IS NULL)         AS open_without_bucket,
    count(*) FILTER (WHERE NOT is_open AND age_bucket IS NOT NULL) AS bucket_on_not_open,
    count(*) FILTER (WHERE age_bucket IS NOT NULL)                 AS cases_with_bucket,
    count(*) FILTER (WHERE is_open)                                AS open_cases
FROM gold.fact_cases;

-- 6. Open cases by age bucket
SELECT age_bucket,
       count(*) AS open_cases,
       round(100.0 * count(*) / sum(count(*)) OVER (), 1) AS pct
FROM gold.fact_cases
WHERE is_open
GROUP BY age_bucket, age_bucket_order
ORDER BY age_bucket_order;

-- 7. A first look: time to close for field service requests in 2025, by service group
SELECT s.service_group,
       count(*) AS closed_cases,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY f.days_to_close)::numeric, 1) AS median_days,
       round(percentile_cont(0.9) WITHIN GROUP (ORDER BY f.days_to_close)::numeric, 1) AS p90_days
FROM gold.fact_cases f
JOIN gold.dim_service s ON s.service_key = f.service_key
JOIN gold.dim_date d    ON d.date_key = f.open_date_key
WHERE f.status_group = 'Closed'
  AND s.request_kind = 'Service request'
  AND d.year = 2025
GROUP BY s.service_group
ORDER BY closed_cases DESC;
