-- Each (department, request type) appears once in type_map.

select reason, type_clean, count(*) as rows_found
from {{ ref('type_map') }}
group by reason, type_clean
having count(*) > 1
