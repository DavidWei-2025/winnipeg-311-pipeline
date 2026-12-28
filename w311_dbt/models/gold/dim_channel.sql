-- One row per channel, with its channel group.

{{
    config(
        indexes=[
            {'columns': ['channel_key'], 'unique': True},
            {'columns': ['channel_type'], 'unique': True},
        ],
    )
}}

select
    row_number() over (order by channel_type)::integer as channel_key,
    channel_type,
    channel_group
from {{ ref('channel_map') }}
