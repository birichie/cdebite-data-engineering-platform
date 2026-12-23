select ping_id, heading_deg
from {{ ref('silver_driver_gps_pings') }}
where heading_deg is null or heading_deg < 0 or heading_deg >= 360
