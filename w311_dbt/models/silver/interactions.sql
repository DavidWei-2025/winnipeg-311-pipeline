-- One row per interaction (case_id + interaction_id), using its latest version in Bronze.
-- Same logic as sql/silver/002_load_interactions.sql. dbt builds the table under a temporary
-- name and swaps it in at the end, so readers see either the old table or the new one.

{{
    config(
        indexes=[
            {'columns': ['case_id', 'interaction_id'], 'unique': True},
            {'columns': ['open_at']},
            {'columns': ['type_clean']},
        ],
        pre_hook="set work_mem = '512MB'",
        post_hook="analyze {{ this }}",
    )
}}

with ranked as (
    -- Number the versions of each interaction, newest first
    select r.*,
           row_number() over w as version_rank,
           count(*)     over (partition by r.case_id, r.interaction_id) as version_count
    from {{ source('bronze', 'service_requests_raw') }} r
    window w as (partition by r.case_id, r.interaction_id
                 order by r.loaded_at desc, r.raw_id desc)
),

latest as (
    select * from ranked where version_rank = 1
),

parsed as (
    select l.*,
           -- Dates come as '2019-07-15T19:31:00.000' (API) or '2019 Jul 15 07:31:00 PM' (export).
           -- Both are Winnipeg local time.
           case
               when nullif(trim(l.open_date), '') is null then null
               when l.open_date like '%T%' then left(trim(l.open_date), 19)::timestamp
               else to_timestamp(trim(l.open_date), 'YYYY Mon DD HH12:MI:SS AM')::timestamp
           end as open_local,
           case
               when nullif(trim(l.closed_date), '') is null then null
               when l.closed_date like '%T%' then left(trim(l.closed_date), 19)::timestamp
               else to_timestamp(trim(l.closed_date), 'YYYY Mon DD HH12:MI:SS AM')::timestamp
           end as closed_local,
           -- Points come as GeoJSON text (API) or 'POINT (lon lat)' (export).
           -- Plain string functions instead of a regular expression: much faster, and this
           -- expression is evaluated several times per row.
           case
               when left(l.geometry, 1) = '{' then (l.geometry::jsonb -> 'coordinates' ->> 0)::double precision
               else split_part(btrim(split_part(split_part(l.geometry, '(', 2), ')', 1)), ' ', 1)::double precision
           end as lon,
           case
               when left(l.geometry, 1) = '{' then (l.geometry::jsonb -> 'coordinates' ->> 1)::double precision
               else split_part(btrim(split_part(split_part(l.geometry, '(', 2), ')', 1)), ' ', 2)::double precision
           end as lat
    from latest l
)

select
    p.case_id,
    p.interaction_id,
    nullif(trim(p.channel_type), '')                                    as channel_type,
    nullif(trim(p.subject), '')                                         as subject,
    nullif(trim(p.reason), '')                                          as reason,
    nullif(trim(p.type), '')                                            as type,
    nullif(regexp_replace(trim(p.type), '_vof$', '', 'i'), '')          as type_clean,
    coalesce(trim(p.type) ~* '_vof$', false)                            as is_vof,
    nullif(trim(p.case_status), '')                                     as case_status,
    nullif(trim(p.neighbourhood), '')                                   as neighbourhood,
    nullif(trim(p.ward), '')                                            as ward,
    p.open_local   at time zone 'America/Winnipeg'                      as open_at,
    p.closed_local at time zone 'America/Winnipeg'                      as closed_at,
    -- Real elapsed time, so a daylight-saving change in between is counted correctly
    round((extract(epoch from (p.closed_local at time zone 'America/Winnipeg')
                            - (p.open_local   at time zone 'America/Winnipeg')) / 86400)::numeric, 2)::numeric(10, 2)
                                                                        as days_to_close,
    -- 262 rows hold the point (-103.49, 0.00): the origin (0, 0) of the City's map grid,
    -- which means "no location". Points outside Winnipeg are stored as NULL.
    case when p.lon between -97.6 and -96.8 and p.lat between 49.6 and 50.1
         then round(p.lon::numeric, 6)::double precision end            as longitude,
    case when p.lon between -97.6 and -96.8 and p.lat between 49.6 and 50.1
         then round(p.lat::numeric, 6)::double precision end            as latitude,
    -- Lineage: which Bronze row this came from
    p.raw_id,
    p.batch_id,
    p.loaded_at                                                         as source_loaded_at,
    p.version_count::integer                                            as version_count,
    now()                                                               as built_at
from parsed p
