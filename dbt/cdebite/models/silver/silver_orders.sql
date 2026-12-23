select
    order_id,
    user_id,
    restaurant_id,
    courier_id,

    order_status,
    upper(trim(promo_code)) as promo_code,
    delivery_latitude,
    delivery_longitude,

    subtotal_amount,
    delivery_fee,
    discount_amount,
    total_amount,

    placed_at,
    preparing_at,
    picked_up_at,
    delivered_at,
    cancelled_at,
    updated_at,

    convert_timezone('Europe/Lisbon', placed_at) as placed_at_local,
    convert_timezone('Europe/Lisbon', delivered_at) as delivered_at_local,
    convert_timezone('Europe/Lisbon', cancelled_at) as cancelled_at_local,

    source_file,
    source_etag,
    loaded_at

from {{ ref('bronze_postgres_orders') }}

qualify row_number() over (
    partition by order_id
    order by updated_at desc nulls last, loaded_at desc, source_file desc
) = 1
