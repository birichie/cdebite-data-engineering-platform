select
    raw_data:ping_id::varchar as ping_id,
    raw_data:courier_id::varchar as courier_id,
    raw_data:order_id::varchar as order_id,
    raw_data:courier_status::varchar as courier_status,

    raw_data:latitude::double as latitude,
    raw_data:longitude::double as longitude,
    raw_data:accuracy_m::double as accuracy_m,
    raw_data:speed_kmh::double as speed_kmh,
    raw_data:heading_deg::double as heading_deg,
    raw_data:battery_pct::integer as battery_pct,

    raw_data:ping_timestamp::timestamp_ltz as ping_timestamp,
    raw_data:received_at::timestamp_ltz as received_at,

    source_file,
    source_etag,
    loaded_at
from {{ source('landing', 's3_driver_gps_pings') }}
