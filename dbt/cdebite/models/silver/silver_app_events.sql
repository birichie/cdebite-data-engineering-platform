select
    event_id,
    session_id,
    user_id,
    restaurant_id,
    order_id,

    event_name,
    parse_json(event_properties) as event_properties,
    upper(trim(promo_code)) as promo_code,

    city,
    device_platform,
    app_version,

    event_timestamp,
    convert_timezone('Europe/Lisbon', event_timestamp) as event_timestamp_local,
    ingested_at,

    source_file,
    source_etag,
    loaded_at

from {{ ref('bronze_s3_app_events') }}