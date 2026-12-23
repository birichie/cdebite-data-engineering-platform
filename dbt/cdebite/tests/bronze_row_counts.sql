{% set datasets = [
    'google_sheets_courier_shifts_incentives',
    'google_sheets_marketing_campaigns_promos',
    'google_sheets_restaurant_commission_contracts',
    'google_sheets_support_refunds_disputes',
    'postgres_couriers',
    'postgres_order_items',
    'postgres_orders',
    'postgres_payments',
    'postgres_restaurants',
    'postgres_users',
    's3_app_events',
    's3_driver_gps_pings'
] %}

with row_counts as (
    {% for dataset in datasets %}
    select
        '{{ dataset }}' as dataset,
        (select count(*) from {{ source('landing', dataset) }}) as landing_rows,
        (select count(*) from {{ ref('bronze_' ~ dataset) }}) as bronze_rows
    {% if not loop.last %}union all{% endif %}
    {% endfor %}
)

select dataset, landing_rows, bronze_rows
from row_counts
where landing_rows <> bronze_rows
