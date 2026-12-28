-- cases takes the type, department, status and dates from one interaction, which is only
-- right if every interaction of a case agrees (was check 7 in sql/silver/checks.sql).
-- If this fails, models/silver/cases.sql needs a rule for choosing between them.

select case_id,
       count(distinct type)        as types,
       count(distinct reason)      as reasons,
       count(distinct case_status) as statuses,
       count(distinct open_at)     as open_dates,
       count(distinct closed_at)   as closed_dates
from {{ ref('interactions') }}
group by case_id
having count(*) > 1
   and (count(distinct type) > 1
        or count(distinct reason) > 1
        or count(distinct case_status) > 1
        or count(distinct open_at) > 1
        or count(distinct closed_at) > 1)
