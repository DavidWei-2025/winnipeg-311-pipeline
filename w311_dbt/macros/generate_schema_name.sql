{#
    Which schema a model or seed is built in.

    dbt's default puts the target schema in front of the folder's schema ("dbt" + "silver" =
    "dbt_silver"). That suits development, but the report reads the plain schemas silver and gold.
    So:
      - target prod: use the folder's schema as it is (silver, gold)
      - any other target (dev): keep dbt's default (dbt_silver, dbt_gold), so a change can be
        built and checked without touching the tables Power BI reads
#}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- elif target.name == 'prod' -%}
        {{ custom_schema_name | trim }}
    {%- else -%}
        {{ target.schema }}_{{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
