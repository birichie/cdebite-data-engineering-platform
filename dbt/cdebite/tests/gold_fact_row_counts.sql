{% set models = [
    ('orders', 'orders'),
    ('order_items', 'order_items'),
    ('payments', 'payments'),
    ('refunds', 'support_refunds_disputes'),
    ('courier_shifts', 'courier_shifts_incentives'),
    ('app_events', 'app_events'),
    ('driver_gps_pings', 'driver_gps_pings')
] %}

with counts as (
    {% for fact, source in models %}
    select
        '{{ fact }}' as dataset,
        (select count(*) from {{ ref('silver_' ~ source) }}) as silver_rows,
        (select count(*) from {{ ref('fct_' ~ fact) }}) as gold_rows
    {% if not loop.last %}union all{% endif %}
    {% endfor %}
)

select *
from counts
where silver_rows <> gold_rows
