-- Open cases at build time, by service group, department and age.
-- The age buckets come from fact_cases, so the rules live in one place.

{{
    config(
        indexes=[
            {'columns': ['service_group', 'department', 'age_bucket'], 'unique': True},
        ],
    )
}}

select
    now()                 as as_of,
    s.service_group,
    s.department,
    f.age_bucket,
    f.age_bucket_order,
    count(*)::integer     as open_cases,
    min(f.open_at)        as oldest_open_at
from {{ ref('fact_cases') }} f
join {{ ref('dim_service') }} s on s.service_key = f.service_key
where f.is_open
group by s.service_group, s.department, f.age_bucket, f.age_bucket_order
