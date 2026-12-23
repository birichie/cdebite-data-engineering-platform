select
    c.customer_id,
    c.signup_date,
    c.city,
    count(o.order_id) as total_orders,
    count(case when o.order_status = 'delivered' then 1 end) as delivered_orders,
    min(case when o.order_status = 'delivered' then o.order_date end) as first_delivered_order_date,
    max(case when o.order_status = 'delivered' then o.order_date end) as last_delivered_order_date,
    coalesce(sum(case when o.order_status = 'delivered' then o.total_amount else 0 end), 0) as delivered_order_value
from {{ ref('dim_customers') }} c
left join {{ ref('fct_orders') }} o
    on c.customer_id = o.customer_id
group by c.customer_id, c.signup_date, c.city
