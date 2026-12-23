select
    ping_id,
    courier_id,
    order_id,
    ping_timestamp_local::date as ping_date,
    ping_timestamp_local,
    courier_status,
    latitude,
    longitude,
    accuracy_m,
    speed_kmh,
    heading_deg,
    battery_pct
from {{ ref('silver_driver_gps_pings') }}
