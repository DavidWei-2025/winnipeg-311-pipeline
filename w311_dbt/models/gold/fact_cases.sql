-- One row per case, with integer keys to the four dimensions.
-- Same logic as sql/gold/003_load_fact.sql. The age columns use the time of the build.

{{
    config(
        indexes=[
            {'columns': ['case_id'], 'unique': True},
            {'columns': ['open_date_key']},
            {'columns': ['service_key']},
        ],
        pre_hook="set work_mem = '512MB'",
        post_hook="analyze {{ this }}",
    )
}}

select
    c.case_id,
    to_char(c.open_at   at time zone 'America/Winnipeg', 'YYYYMMDD')::integer as open_date_key,  -- Winnipeg local date
    to_char(c.closed_at at time zone 'America/Winnipeg', 'YYYYMMDD')::integer as close_date_key, -- NULL while open
    s.service_key,
    ch.channel_key,                                    -- channel of the first report
    l.location_key,
    coalesce(c.case_status, 'Unknown')                 as case_status,
    case
        when c.case_status in ('Open', 'In-Progress') then 'Open'
        when c.case_status = 'NA'                     then 'Handled at first contact'
        else 'Closed'
    end                                                as status_group,
    coalesce(c.case_status in ('Open', 'In-Progress'), false) as is_open,
    c.open_at,
    c.closed_at,
    c.days_to_close,                                   -- closed cases only
    a.days_open::numeric(10, 2)                        as days_open,  -- open cases only: age at build time
    -- Age buckets for open cases (NULL for other cases, because days_open is NULL)
    case
        when a.days_open is null then null
        when a.days_open <= 7    then '0-7 days'
        when a.days_open <= 30   then '8-30 days'
        when a.days_open <= 90   then '31-90 days'
        when a.days_open <= 365  then '91-365 days'
        else 'Over 1 year'
    end                                                as age_bucket,
    case
        when a.days_open is null then null
        when a.days_open <= 7    then 1
        when a.days_open <= 30   then 2
        when a.days_open <= 90   then 3
        when a.days_open <= 365  then 4
        else 5
    end                                                as age_bucket_order,
    c.interaction_count,
    c.longitude,
    c.latitude
from {{ ref('cases') }} c
-- Age of an open case at build time, computed once and used by the three columns above
cross join lateral (
    select case when c.case_status in ('Open', 'In-Progress')
                then round((extract(epoch from now() - c.open_at) / 86400)::numeric, 2)
           end as days_open
) a
join {{ ref('dim_service') }} s
  on s.department = coalesce(c.reason, '') and s.request_type = coalesce(c.type_clean, '')
join {{ ref('dim_channel') }} ch
  on ch.channel_type = coalesce(c.first_channel_type, '')
join {{ ref('dim_location') }} l
  on l.neighbourhood = coalesce(c.neighbourhood, 'Unknown') and l.ward = coalesce(c.ward, 'Unknown')
where c.open_at is not null
