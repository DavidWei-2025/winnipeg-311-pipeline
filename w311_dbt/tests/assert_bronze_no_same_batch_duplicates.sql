-- No load stores two versions of the same interaction (was check 5 in sql/silver/checks.sql).
-- If it did, the export held the same interaction twice with different values, and
-- "latest version" would not be well defined.

select case_id, interaction_id, batch_id, count(*) as versions
from {{ source('bronze', 'service_requests_raw') }}
group by case_id, interaction_id, batch_id
having count(*) > 1
