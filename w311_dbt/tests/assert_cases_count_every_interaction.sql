-- cases has one row for every case in interactions, and counts every interaction once
-- (was check 6 in sql/silver/checks.sql). Returns a row only when the numbers differ.

with numbers as (
    select
        (select count(*)                 from {{ ref('cases') }})        as case_rows,
        (select count(distinct case_id)  from {{ ref('interactions') }}) as cases_in_interactions,
        (select sum(interaction_count)   from {{ ref('cases') }})        as interactions_counted,
        (select count(*)                 from {{ ref('interactions') }}) as interaction_rows
)

select *
from numbers
where case_rows <> cases_in_interactions
   or interactions_counted <> interaction_rows
