select
    raw_data:order_id::varchar as order_id,
    raw_data:user_id::varchar as user_id,
    raw_data:restaurant_id::varchar as restaurant_id,
    raw_data:courier_id::varchar as courier_id,

    raw_data:order_status::varchar as order_status,
    raw_data:promo_code::varchar as promo_code,
    raw_data:delivery_latitude::number(18, 9) as delivery_latitude,
    raw_data:delivery_longitude::number(18, 9) as delivery_longitude,

    raw_data:subtotal_amount::number(20, 2) as subtotal_amount,
    raw_data:delivery_fee::number(20, 2) as delivery_fee,
    raw_data:discount_amount::number(20, 2) as discount_amount,
    raw_data:total_amount::number(20, 2) as total_amount,

    raw_data:placed_at::timestamp_ltz as placed_at,
    raw_data:preparing_at::timestamp_ltz as preparing_at,
    raw_data:picked_up_at::timestamp_ltz as picked_up_at,
    raw_data:delivered_at::timestamp_ltz as delivered_at,
    raw_data:cancelled_at::timestamp_ltz as cancelled_at,
    raw_data:updated_at::timestamp_ltz as updated_at,

    source_file,
    source_etag,
    loaded_at
from {{ source('landing', 'postgres_orders') }}
