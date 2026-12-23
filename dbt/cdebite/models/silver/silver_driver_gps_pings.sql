select
    ping_id,
    courier_id,
    order_id,
    courier_status,

    latitude,
    longitude,
    accuracy_m,
    speed_kmh,
    case
        when heading_deg = 360 then 0
        else heading_deg
    end as heading_deg,
    battery_pct,

    ping_timestamp,
    convert_timezone('Europe/Lisbon', ping_timestamp) as ping_timestamp_local,
    received_at,

    source_file,
    source_etag,
    loaded_at

from {{ ref('bronze_s3_driver_gps_pings') }}

qualify row_number() over (
    partition by ping_id
    order by received_at, loaded_at, source_file
) = 1