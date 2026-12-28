-- Open cases by age bucket (was check 6 in sql/gold/checks.sql).
-- On Dec 23, 2026, 69.2% of open cases had been open for more than a year.

select age_bucket,
       count(*) as open_cases,
       round(100.0 * count(*) / sum(count(*)) over (), 1) as pct
from {{ ref('fact_cases') }}
where is_open
group by age_bucket, age_bucket_order
order by age_bucket_order
