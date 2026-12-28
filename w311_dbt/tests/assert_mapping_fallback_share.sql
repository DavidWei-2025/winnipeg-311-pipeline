-- Cases whose service group is a fallback ("Other ...") should stay under 2% of all cases
-- (1.05% on Dec 24, 2026; was check 8 in sql/silver/checks.sql).
-- A warning, not an error: it means new request types need rules in seeds/type_rules.csv.

{{ config(severity='warn') }}

with shares as (
    select
        count(*) filter (where m.service_group like 'Other%') as fallback_cases,
        count(*)                                              as all_cases
    from {{ ref('cases') }} c
    join {{ ref('type_map') }} m
      on m.reason = coalesce(c.reason, '') and m.type_clean = coalesce(c.type_clean, '')
)

select fallback_cases, all_cases,
       round(100.0 * fallback_cases / all_cases, 2) as fallback_pct
from shares
where fallback_cases > 0.02 * all_cases
