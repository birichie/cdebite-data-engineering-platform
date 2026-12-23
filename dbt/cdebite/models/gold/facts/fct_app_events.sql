select
    event_id,
    session_id,
    user_id as customer_id,
    restaurant_id,
    order_id,
    event_timestamp_local::date as event_date,
    event_timestamp_local,
    event_name,
    event_properties,
    promo_code,
    city,
    device_platform,
    app_version
from {{ ref('silver_app_events') }}
