-- The last rule (highest priority number) of each rule file is '.' for every department,
-- so every type and channel gets a result. Returns the files whose last rule is wrong.

with last_rules as (
    (select 'type_rules' as rule_file, pattern, reason
     from {{ ref('type_rules') }} order by priority desc limit 1)
    union all
    (select 'winter_rules', pattern, null
     from {{ ref('winter_rules') }} order by priority desc limit 1)
    union all
    (select 'kind_rules', pattern, null
     from {{ ref('kind_rules') }} order by priority desc limit 1)
    union all
    (select 'channel_rules', pattern, null
     from {{ ref('channel_rules') }} order by priority desc limit 1)
)

select *
from last_rules
where pattern <> '.' or reason is not null
