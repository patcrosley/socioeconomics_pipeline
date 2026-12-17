{% macro latest(relation, nk, extract_dt) -%}
    SELECT * FROM {{ relation }}
QUALIFY ROW_NUMBER() OVER (PARTITION BY {{ nk }} ORDER BY {{ extract_dt }} DESC) = 1
{%- endmacro %}
