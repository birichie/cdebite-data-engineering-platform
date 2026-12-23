{% macro sheets_timestamp(column) -%}
    dateadd(second, round({{ column }} * 86400), '1899-12-30'::timestamp_ntz)
{%- endmacro %}
