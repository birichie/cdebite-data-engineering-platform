{% set datasets = [
    ('postgres', 'users', 'user_id', false),
    ('postgres', 'restaurants', 'restaurant_id', false),
    ('postgres', 'orders', 'order_id', false),
    ('postgres', 'payments', 'payment_id', false),
    ('postgres', 'couriers', 'courier_id', true),
    ('postgres', 'order_items', 'order_item_id', true),
    ('s3', 'app_events', 'event_id', false),
    ('s3', 'driver_gps_pings', 'ping_id', false),
    ('google_sheets', 'courier_shifts_incentives', 'shift_id', true),
    ('google_sheets', 'marketing_campaigns_promos', 'campaign_promo_id', true),
    ('google_sheets', 'restaurant_commission_contracts', 'contract_id', true),
    ('google_sheets', 'support_refunds_disputes', 'ticket_id', true)
] %}

with counts as (
    {% for prefix, dataset, key, snapshot in datasets %}
    {% set bronze = ref('bronze_' ~ prefix ~ '_' ~ dataset) %}
    select
        '{{ dataset }}' as dataset,
        count(distinct {{ key }}) as expected_rows,
        (select count(*) from {{ ref('silver_' ~ dataset) }}) as actual_rows
    from {{ bronze }}
    {% if snapshot %}
    where source_file = (select max(source_file) from {{ bronze }})
    {% endif %}
    {% if not loop.last %}union all{% endif %}
    {% endfor %}
)

select *
from counts
where expected_rows <> actual_rows
