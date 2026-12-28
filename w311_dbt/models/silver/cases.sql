-- One row per case. Every interaction of a case carries the same type, reason, status,
-- open date and closed date; only the channel and the location differ, because several
-- people can report the same problem. Same logic as sql/silver/003_load_cases.sql.

{{
    config(
        indexes=[
            {'columns': ['case_id'], 'unique': True},
            {'columns': ['open_at']},
            {'columns': ['type_clean']},
        ],
        pre_hook="set work_mem = '512MB'",
        post_hook="analyze {{ this }}",
    )
}}

with first_report as (
    -- The first interaction of each case. interaction_id is a number stored as text,
    -- so sort by length first: '99' must come before '100'.
    select distinct on (case_id) *
    from {{ ref('interactions') }}
    order by case_id, length(interaction_id), interaction_id
),

located_report as (
    -- The first interaction that has a location (false sorts before true)
    select distinct on (case_id) case_id, neighbourhood, ward, longitude, latitude
    from {{ ref('interactions') }}
    order by case_id, (longitude is null), length(interaction_id), interaction_id
),

counts as (
    select case_id,
           count(*)                                                 as interaction_count,
           count(distinct longitude::text || ' ' || latitude::text) as location_count,
           count(distinct channel_type)                             as channel_count
    from {{ ref('interactions') }}
    group by case_id
)

select
    f.case_id,
    f.subject,
    f.reason,
    f.type,
    f.type_clean,
    f.is_vof,
    f.case_status,
    f.open_at,
    f.closed_at,
    f.days_to_close,
    -- From the first interaction: the original report
    f.interaction_id               as first_interaction_id,
    f.channel_type                 as first_channel_type,
    -- From the first interaction that has a location (or the first one, if none has)
    l.neighbourhood,
    l.ward,
    l.longitude,
    l.latitude,
    -- How many times the problem was reported, from how many places and channels
    c.interaction_count::integer   as interaction_count,
    c.location_count::integer      as location_count,
    c.channel_count::integer       as channel_count,
    now()                          as built_at
from first_report f
join located_report l using (case_id)
join counts c         using (case_id)
