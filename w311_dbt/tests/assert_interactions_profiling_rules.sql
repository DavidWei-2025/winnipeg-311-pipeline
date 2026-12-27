-- Rules found while profiling the data (was check 3 in sql/silver/checks.sql):
-- a closed status has a closed date and an open status does not, nothing closes before it
-- opens, open dates fall between 2019 and now, and points are inside Winnipeg.

select case_id, interaction_id, case_status, open_at, closed_at, days_to_close, longitude, latitude
from {{ ref('interactions') }}
where (closed_at is null     and case_status not in ('Open', 'In-Progress'))
   or (closed_at is not null and case_status in ('Open', 'In-Progress'))
   or days_to_close < 0
   or open_at < '2019-01-01' or open_at > now()
   or longitude not between -97.6 and -96.8
   or latitude  not between  49.6 and  50.1
