-- The summary tables add up to the fact table (was check 4 in sql/gold/checks.sql).

with numbers as (
    select
        (select sum(cases)      from {{ ref('monthly_service_summary') }}) as summary_cases,
        (select count(*)        from {{ ref('fact_cases') }})              as fact_cases,
        (select sum(open_cases) from {{ ref('open_backlog') }})            as backlog_cases,
        (select count(*)        from {{ ref('fact_cases') }} where is_open) as open_cases
)

select *
from numbers
where summary_cases <> fact_cases
   or backlog_cases <> open_cases
