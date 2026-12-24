-- Data quality checks for silver.interactions.
-- Run after each Silver build. Each query returns a small table to read.

-- 1. Row counts: Silver should hold one row per interaction in Bronze
SELECT
    (SELECT count(*) FROM silver.interactions) AS silver_rows,
    (SELECT count(*) FROM (SELECT DISTINCT case_id, interaction_id
                           FROM bronze.service_requests_raw) x) AS bronze_interactions,
    (SELECT count(DISTINCT case_id) FROM silver.interactions) AS cases;

-- 2. Values that did not parse: text was there, but the typed column is NULL (expect all 0)
SELECT
    count(*) FILTER (WHERE r.open_date   IS NOT NULL AND s.open_at   IS NULL) AS open_date_failed,
    count(*) FILTER (WHERE r.closed_date IS NOT NULL AND s.closed_at IS NULL) AS closed_date_failed,
    -- geometry_failed leaves out the placeholder point (-103.49, 0.00), counted next
    count(*) FILTER (WHERE r.geometry    IS NOT NULL AND s.longitude IS NULL
                       AND r.geometry !~ '-103\.4')                                     AS geometry_failed,
    -- Placeholder points (-103.49, 0.00) that Silver stores as NULL (262 on Dec 24, 2026)
    count(*) FILTER (WHERE r.geometry    IS NOT NULL AND s.longitude IS NULL)             AS geometry_set_to_null
FROM silver.interactions s
JOIN bronze.service_requests_raw r ON r.raw_id = s.raw_id;

-- 3. Rules from profiling
SELECT
    count(*) FILTER (WHERE closed_at IS NULL AND case_status NOT IN ('Open', 'In-Progress')) AS closed_status_without_date,
    count(*) FILTER (WHERE closed_at IS NOT NULL AND case_status IN ('Open', 'In-Progress')) AS open_status_with_date,
    count(*) FILTER (WHERE days_to_close < 0)                                              AS closed_before_open,
    count(*) FILTER (WHERE open_at < '2019-01-01' OR open_at > now())                     AS open_date_out_of_range,
    count(*) FILTER (WHERE longitude NOT BETWEEN -97.6 AND -96.8
                        OR latitude  NOT BETWEEN  49.6 AND  50.1)                          AS point_outside_winnipeg
FROM silver.interactions;

-- 4. Interactions with more than one version in Bronze (changed over time)
SELECT version_count, count(*) AS interactions
FROM silver.interactions
GROUP BY version_count
ORDER BY version_count;

-- 5. Two versions of the same interaction loaded in the same batch.
--    Should be 0: it would mean the export held the same interaction twice with different values.
SELECT count(*) AS same_batch_duplicates
FROM (
    SELECT case_id, interaction_id, batch_id
    FROM bronze.service_requests_raw
    GROUP BY case_id, interaction_id, batch_id
    HAVING count(*) > 1
) d;

-- 6. silver.cases: one row per case, and every interaction counted once
SELECT
    (SELECT count(*) FROM silver.cases)                   AS case_rows,
    (SELECT count(DISTINCT case_id) FROM silver.interactions) AS cases_in_interactions,
    (SELECT sum(interaction_count) FROM silver.cases)      AS interactions_counted,
    (SELECT count(*) FROM silver.interactions)             AS interaction_rows;

-- 7. silver.cases takes type, status and dates from one interaction, which is only right if
--    all interactions of a case agree. Expect all 0; if not, 003_load_cases.sql needs a new rule.
SELECT
    count(*) FILTER (WHERE d_type   > 1) AS type_differs,
    count(*) FILTER (WHERE d_reason > 1) AS reason_differs,
    count(*) FILTER (WHERE d_status > 1) AS status_differs,
    count(*) FILTER (WHERE d_open   > 1) AS open_at_differs,
    count(*) FILTER (WHERE d_closed > 1) AS closed_at_differs
FROM (
    SELECT case_id,
           count(DISTINCT type)        AS d_type,
           count(DISTINCT reason)      AS d_reason,
           count(DISTINCT case_status) AS d_status,
           count(DISTINCT open_at)     AS d_open,
           count(DISTINCT closed_at)   AS d_closed
    FROM silver.interactions
    GROUP BY case_id
    HAVING count(*) > 1
) x;

-- 8. Mapping coverage: share of cases in each service group. "Other ..." groups are the
--    fallbacks; together they should stay under about 2% (1.05% on Dec 24, 2026).
SELECT m.service_group,
       count(*)                                          AS cases,
       round(100.0 * count(*) / sum(count(*)) OVER (), 2) AS pct
FROM silver.cases c
JOIN silver.type_map m
  ON m.reason = coalesce(c.reason, '') AND m.type_clean = coalesce(c.type_clean, '')
GROUP BY m.service_group
ORDER BY cases DESC;

-- 9. Channels that no rule recognised (expect only 'Unknown' itself)
SELECT channel_type FROM silver.channel_map WHERE channel_group = 'Unknown';
