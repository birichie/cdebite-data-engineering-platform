select
    shift_id,
    courier_id,
    city,
    vehicle_type,
    {{ sheets_timestamp('shift_start_ts') }} as shift_start_local,
    {{ sheets_timestamp('shift_end_ts') }} as shift_end_local,
    base_hourly_rate::number(18, 2) as base_hourly_rate,
    peak_bonus_per_order::number(18, 2) as peak_bonus_per_order,

    source_file,
    source_etag,
    loaded_at
from {{ ref('bronze_google_sheets_courier_shifts_incentives') }}

qualify dense_rank() over (
    order by split_part(source_file, '/', 3) desc
) = 1
