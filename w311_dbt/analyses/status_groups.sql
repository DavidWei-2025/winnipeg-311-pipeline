-- Cases by status group (was check 3 in sql/gold/checks.sql).
-- Profiling found Closed 67.0%, Handled at first contact (NA) 28.6%, Open 4.5%.
-- An analysis is compiled by dbt but not run: copy the SQL from
-- target/compiled/winnipeg_311/analyses/ and run it in pgAdmin.

select status_group,
       count(*) as cases,
       round(100.0 * count(*) / sum(count(*)) over (), 1) as pct
from {{ ref('fact_cases') }}
group by status_group
order by cases desc
