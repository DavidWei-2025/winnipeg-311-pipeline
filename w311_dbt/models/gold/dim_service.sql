-- One row per (department, request type), with the mapping results from Silver.
-- The key is a plain integer, which Power BI joins fastest. Keys are rebuilt on every run,
-- so always rebuild fact_cases with this model (dbt build does, and so does --select dim_service+).

{{
    config(
        indexes=[
            {'columns': ['service_key'], 'unique': True},
            {'columns': ['department', 'request_type'], 'unique': True},
        ],
    )
}}

select
    row_number() over (order by reason, type_clean)::integer as service_key,
    reason        as department,
    type_clean    as request_type,
    service_group,
    request_kind,
    is_winter,
    winter_group
from {{ ref('type_map') }}
