-- Monthly volumes and time to close, by service group and request kind.
-- Medians and 90th percentiles are computed here because they cannot be added up from
-- smaller groups. Same logic as sql/gold/004_load_summaries.sql.

{{
    config(
        indexes=[
            {'columns': ['month_start', 'service_group', 'request_kind'], 'unique': True},
        ],
    )
}}

select
    d.month_start,
    s.service_group,
    s.request_kind,
    bool_or(s.is_winter)                                         as is_winter,  -- a service group is all winter or not
    count(*)::integer                                            as cases,
    sum(f.interaction_count)::integer                            as interactions,
    (count(*) filter (where f.status_group = 'Closed'))::integer as closed_cases,  -- not 'Handled at first contact'
    (count(*) filter (where f.is_open))::integer                 as still_open,
    (percentile_cont(0.5) within group (order by f.days_to_close)
        filter (where f.status_group = 'Closed'))::numeric(10, 2) as median_days_to_close,
    (percentile_cont(0.9) within group (order by f.days_to_close)
        filter (where f.status_group = 'Closed'))::numeric(10, 2) as p90_days_to_close
from {{ ref('fact_cases') }} f
join {{ ref('dim_date') }} d    on d.date_key = f.open_date_key
join {{ ref('dim_service') }} s on s.service_key = f.service_key
group by d.month_start, s.service_group, s.request_kind
