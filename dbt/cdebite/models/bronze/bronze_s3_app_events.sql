select
    raw_data:event_id::varchar as event_id,
    raw_data:session_id::varchar as session_id,
    raw_data:user_id::varchar as user_id,
    raw_data:restaurant_id::varchar as restaurant_id,
    raw_data:order_id::varchar as order_id,

    raw_data:event_name::varchar as event_name,
    raw_data:event_properties::varchar as event_properties,
    raw_data:promo_code::varchar as promo_code,

    raw_data:city::varchar as city,
    raw_data:device_platform::varchar as device_platform,
    raw_data:app_version::varchar as app_version,

    raw_data:event_timestamp::timestamp_ltz as event_timestamp,
    raw_data:ingested_at::timestamp_ltz as ingested_at,

    source_file,
    source_etag,
    loaded_at
from {{ source('landing', 's3_app_events') }}
