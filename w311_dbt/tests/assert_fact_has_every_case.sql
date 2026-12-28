-- fact_cases holds every case from Silver once (was check 1 in sql/gold/checks.sql).
-- Returns a row only when the counts differ, for example when a case found no
-- dimension row and the join dropped it.

with numbers as (
    select
        (select count(*) from {{ ref('cases') }} where open_at is not null) as silver_cases,
        (select count(*) from {{ ref('fact_cases') }})                      as fact_rows,
        (select sum(interaction_count) from {{ ref('cases') }})             as silver_interactions,
        (select sum(interaction_count) from {{ ref('fact_cases') }})        as fact_interactions
)

select *
from numbers
where silver_cases <> fact_rows
   or silver_interactions <> fact_interactions
