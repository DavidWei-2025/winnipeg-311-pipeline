-- Each interaction (case_id + interaction_id) appears once in Silver.
-- A test passes when its query returns no rows.

select case_id, interaction_id, count(*) as rows_found
from {{ ref('interactions') }}
group by case_id, interaction_id
having count(*) > 1
