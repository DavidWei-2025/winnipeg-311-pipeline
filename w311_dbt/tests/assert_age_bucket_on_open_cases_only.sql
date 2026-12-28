-- Every open case has an age bucket and no other case has one
-- (was check 5 in sql/gold/checks.sql).

select case_id, status_group, is_open, days_open, age_bucket, age_bucket_order
from {{ ref('fact_cases') }}
where (is_open and (age_bucket is null or age_bucket_order is null))
   or (not is_open and (age_bucket is not null or age_bucket_order is not null))
