select
    shift_id,
    courier_id,
    city,
    vehicle_type,
    shift_start_local::date as shift_date,
    shift_start_local,
    shift_end_local,
    round(datediff(second, shift_start_local, shift_end_local) / 3600, 2) as scheduled_hours,
    base_hourly_rate,
    peak_bonus_per_order
from {{ ref('silver_courier_shifts_incentives') }}
