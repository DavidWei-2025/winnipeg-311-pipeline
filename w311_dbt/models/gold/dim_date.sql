-- One row per calendar day, from 2019-01-01 to the end of next year.
-- Same logic as sql/gold/002_load_dims.sql.

{{
    config(
        indexes=[
            {'columns': ['date_key'], 'unique': True},
            {'columns': ['date'], 'unique': True},
        ],
    )
}}

select
    to_char(d, 'YYYYMMDD')::integer      as date_key,      -- yyyymmdd, for example 20261225
    d                                    as date,
    extract(year    from d)::integer     as year,
    extract(quarter from d)::integer     as quarter,
    extract(month   from d)::integer     as month,
    to_char(d, 'Mon')                    as month_name,    -- 'Jan', 'Feb', ...
    date_trunc('month', d)::date         as month_start,
    extract(week    from d)::integer     as iso_week,
    extract(isodow  from d)::integer     as day_of_week,   -- 1 = Monday ... 7 = Sunday
    to_char(d, 'Dy')                     as day_name,      -- 'Mon', 'Tue', ...
    extract(isodow  from d) in (6, 7)    as is_weekend,
    -- A Winnipeg winter crosses New Year, so it is named after both years:
    -- '2025-26' for November 2025 to April 2026, and NULL from May to October
    case
        when extract(month from d) >= 11
            then extract(year from d)::text || '-' || to_char(d + interval '1 year', 'YY')
        when extract(month from d) <= 4
            then extract(year from d - interval '1 year')::text || '-' || to_char(d, 'YY')
    end                                  as winter_season
from generate_series(
         date '2019-01-01',
         (date_trunc('year', now()) + interval '2 years' - interval '1 day')::date,
         interval '1 day'
     ) as g(day)
cross join lateral (select g.day::date as d) x
