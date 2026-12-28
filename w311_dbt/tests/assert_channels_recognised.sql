-- Every channel is recognised by a rule, except the value 'Unknown' itself
-- (was check 9 in sql/silver/checks.sql).
-- A warning, not an error: a new channel needs a rule in seeds/channel_rules.csv.

{{ config(severity='warn') }}

select channel_type, channel_group
from {{ ref('channel_map') }}
where channel_group = 'Unknown'
  and channel_type <> 'Unknown'
