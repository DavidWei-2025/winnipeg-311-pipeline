-- Time to close for field service requests opened in 2025, by service group
-- (was check 7 in sql/gold/checks.sql).

select s.service_group,
       count(*) as closed_cases,
       round(percentile_cont(0.5) within group (order by f.days_to_close)::numeric, 1) as median_days,
       round(percentile_cont(0.9) within group (order by f.days_to_close)::numeric, 1) as p90_days
from {{ ref('fact_cases') }} f
join {{ ref('dim_service') }} s on s.service_key = f.service_key
join {{ ref('dim_date') }} d    on d.date_key = f.open_date_key
where f.status_group = 'Closed'
  and s.request_kind = 'Service request'
  and d.year = 2025
group by s.service_group
order by closed_cases desc
