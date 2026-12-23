select
    order_id,
    user_id as customer_id,
    restaurant_id,
    courier_id,
    placed_at_local::date as order_date,
    order_status,
    promo_code,

    subtotal_amount,
    delivery_fee,
    discount_amount,
    total_amount,

    placed_at_local,
    delivered_at_local,
    cancelled_at_local,
    round(datediff(second, placed_at, delivered_at) / 60, 2) as order_to_delivery_minutes,
    round(datediff(second, picked_up_at, delivered_at) / 60, 2) as pickup_to_delivery_minutes

from {{ ref('silver_orders') }}
