-- One row per (neighbourhood, ward); 'Unknown' when a case has no location.

{{
    config(
        indexes=[
            {'columns': ['location_key'], 'unique': True},
            {'columns': ['neighbourhood', 'ward'], 'unique': True},
        ],
    )
}}

select
    row_number() over (order by neighbourhood, ward)::integer as location_key,
    neighbourhood,
    ward
from (
    select distinct coalesce(neighbourhood, 'Unknown') as neighbourhood,
                    coalesce(ward, 'Unknown')          as ward
    from {{ ref('cases') }}
) l
