-- Every date and point that has text in Bronze is parsed in Silver
-- (was check 2 in sql/silver/checks.sql).
-- The placeholder point (-103.49, 0.00) is stored as NULL on purpose, so it is left out.

select s.case_id, s.interaction_id, r.open_date, r.closed_date, r.geometry
from {{ ref('interactions') }} s
join {{ source('bronze', 'service_requests_raw') }} r on r.raw_id = s.raw_id
where (r.open_date   is not null and s.open_at   is null)
   or (r.closed_date is not null and s.closed_at is null)
   or (r.geometry    is not null and s.longitude is null and r.geometry !~ '-103\.4')
