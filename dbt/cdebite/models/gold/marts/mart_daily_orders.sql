select
    order_date,
    count(*) as total_orders,
    count(case when order_status = 'delivered' then 1 end) as delivered_orders,
    count(case when order_status = 'cancelled' then 1 end) as cancelled_orders,
    count(distinct customer_id) as ordering_customers,
    count(case when promo_code is not null and promo_code <> '' then 1 end) as orders_with_promo,
    sum(case when order_status = 'delivered' then total_amount else 0 end) as delivered_order_value,
    round(avg(case when order_status = 'delivered' then order_to_delivery_minutes end), 2) as avg_delivery_minutes
from {{ ref('fct_orders') }}
group by order_date
