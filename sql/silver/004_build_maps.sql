-- Apply the mapping rules (loaded from mappings/*.csv just before this file runs)
-- to every (department, type) and every channel in Silver.
-- For each value, the matching rule with the lowest priority number wins.

TRUNCATE silver.type_map, silver.channel_map;

INSERT INTO silver.type_map (
    reason, type_clean, service_group, is_winter, winter_group, request_kind, type_rule_priority
)
SELECT t.reason,
       t.type_clean,
       g.service_group,
       g.is_winter,
       w.winter_group,
       k.request_kind,
       g.priority
FROM (
    SELECT DISTINCT coalesce(reason, '') AS reason, coalesce(type_clean, '') AS type_clean
    FROM silver.cases
) t
CROSS JOIN LATERAL (
    SELECT r.priority, r.service_group, r.is_winter
    FROM silver.type_rules r
    WHERE (r.reason IS NULL OR r.reason = t.reason)
      AND t.type_clean ~* r.pattern
    ORDER BY r.priority
    LIMIT 1
) g
CROSS JOIN LATERAL (
    SELECT r.request_kind
    FROM silver.kind_rules r
    WHERE t.type_clean ~* r.pattern
    ORDER BY r.priority
    LIMIT 1
) k
LEFT JOIN LATERAL (
    SELECT r.winter_group
    FROM silver.winter_rules r
    WHERE t.type_clean ~* r.pattern
    ORDER BY r.priority
    LIMIT 1
) w ON g.is_winter;

INSERT INTO silver.channel_map (channel_type, channel_group)
SELECT c.channel_type, m.channel_group
FROM (
    SELECT DISTINCT coalesce(channel_type, '') AS channel_type
    FROM silver.interactions
) c
CROSS JOIN LATERAL (
    SELECT r.channel_group
    FROM silver.channel_rules r
    WHERE c.channel_type ~* r.pattern
    ORDER BY r.priority
    LIMIT 1
) m;
