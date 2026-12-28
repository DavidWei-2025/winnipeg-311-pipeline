-- One row per (department, request type), with the result of the mapping rules
-- in seeds/*.csv. For each value, the matching rule with the lowest priority number wins.
-- Same logic as sql/silver/004_build_maps.sql, with one fix: the catch-all rule '.' also
-- takes empty values. A regular expression needs at least one character to match, so before
-- the fix an empty type got no row here, and fact_cases silently dropped its cases.

{{
    config(
        indexes=[
            {'columns': ['reason', 'type_clean'], 'unique': True},
        ],
    )
}}

select
    t.reason,
    t.type_clean,
    g.service_group,
    g.is_winter,
    w.winter_group,                   -- only for winter types
    k.request_kind,
    g.priority as type_rule_priority  -- which rule matched, to explain the result
from (
    select distinct coalesce(reason, '') as reason, coalesce(type_clean, '') as type_clean
    from {{ ref('cases') }}
) t
cross join lateral (
    select r.priority, r.service_group, r.is_winter
    from {{ ref('type_rules') }} r
    where (r.reason is null or r.reason = t.reason)
      and (t.type_clean ~* r.pattern or (t.type_clean = '' and r.pattern = '.'))
    order by r.priority
    limit 1
) g
cross join lateral (
    select r.request_kind
    from {{ ref('kind_rules') }} r
    where t.type_clean ~* r.pattern or (t.type_clean = '' and r.pattern = '.')
    order by r.priority
    limit 1
) k
left join lateral (
    select r.winter_group
    from {{ ref('winter_rules') }} r
    where t.type_clean ~* r.pattern or (t.type_clean = '' and r.pattern = '.')
    order by r.priority
    limit 1
) w on g.is_winter
