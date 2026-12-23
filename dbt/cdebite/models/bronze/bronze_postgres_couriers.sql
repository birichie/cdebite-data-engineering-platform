select
    raw_data:courier_id::varchar as courier_id,
    raw_data:full_name::varchar as full_name,
    raw_data:phone_number::varchar as phone_number,
    raw_data:city::varchar as city,
    raw_data:vehicle_type::varchar as vehicle_type,
    raw_data:created_at::timestamp_ltz as created_at,

    source_file,
    source_etag,
    loaded_at
from {{ source('landing', 'postgres_couriers') }}
