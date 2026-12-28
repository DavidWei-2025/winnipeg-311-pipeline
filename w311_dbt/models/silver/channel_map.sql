-- One row per channel, with the channel group from seeds/channel_rules.csv.
-- Same logic as sql/silver/004_build_maps.sql, with one fix: the catch-all rule '.' also
-- takes an empty channel (see type_map.sql).

{{
    config(
        indexes=[
            {'columns': ['channel_type'], 'unique': True},
        ],
    )
}}

select
    c.channel_type,
    m.channel_group
from (
    select distinct coalesce(channel_type, '') as channel_type
    from {{ ref('interactions') }}
) c
cross join lateral (
    select r.channel_group
    from {{ ref('channel_rules') }} r
    where c.channel_type ~* r.pattern or (c.channel_type = '' and r.pattern = '.')
    order by r.priority
    limit 1
) m
