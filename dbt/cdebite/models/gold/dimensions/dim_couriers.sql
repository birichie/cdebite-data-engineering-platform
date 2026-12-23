select
    courier_id,
    city,
    vehicle_type,
    created_at_local
from {{ ref('silver_couriers') }}
