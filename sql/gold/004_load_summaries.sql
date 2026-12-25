-- Rebuild the summary tables from the star schema.

TRUNCATE gold.monthly_service_summary, gold.open_backlog;

INSERT INTO gold.monthly_service_summary
SELECT d.month_start,
       s.service_group,
       s.request_kind,
       bool_or(s.is_winter),  -- a service group is either all winter or not winter
       count(*),
       sum(f.interaction_count),
       count(*) FILTER (WHERE f.status_group = 'Closed'),
       count(*) FILTER (WHERE f.is_open),
       percentile_cont(0.5) WITHIN GROUP (ORDER BY f.days_to_close)
           FILTER (WHERE f.status_group = 'Closed'),
       percentile_cont(0.9) WITHIN GROUP (ORDER BY f.days_to_close)
           FILTER (WHERE f.status_group = 'Closed')
FROM gold.fact_cases f
JOIN gold.dim_date d    ON d.date_key = f.open_date_key
JOIN gold.dim_service s ON s.service_key = f.service_key
GROUP BY d.month_start, s.service_group, s.request_kind;

INSERT INTO gold.open_backlog
SELECT now(),
       s.service_group,
       s.department,
       b.age_bucket,
       b.age_bucket_order,
       count(*),
       min(f.open_at)
FROM gold.fact_cases f
JOIN gold.dim_service s ON s.service_key = f.service_key
CROSS JOIN LATERAL (
    SELECT CASE
               WHEN f.days_open <= 7   THEN '0-7 days'
               WHEN f.days_open <= 30  THEN '8-30 days'
               WHEN f.days_open <= 90  THEN '31-90 days'
               WHEN f.days_open <= 365 THEN '91-365 days'
               ELSE 'Over 1 year'
           END AS age_bucket,
           CASE
               WHEN f.days_open <= 7   THEN 1
               WHEN f.days_open <= 30  THEN 2
               WHEN f.days_open <= 90  THEN 3
               WHEN f.days_open <= 365 THEN 4
               ELSE 5
           END AS age_bucket_order
) b
WHERE f.is_open
GROUP BY s.service_group, s.department, b.age_bucket, b.age_bucket_order;
