select
    raw_data:shift_id::varchar as shift_id,
    raw_data:courier_id::varchar as courier_id,
    raw_data:city::varchar as city,
    raw_data:vehicle_type::varchar as vehicle_type,

    raw_data:shift_start_ts::double as shift_start_ts,
    raw_data:shift_end_ts::double as shift_end_ts,

    raw_data:base_hourly_rate::double as base_hourly_rate,
    raw_data:peak_bonus_per_order::double as peak_bonus_per_order,

    source_file,
    source_etag,
    loaded_at
from {{ source('landing', 'google_sheets_courier_shifts_incentives') }}
