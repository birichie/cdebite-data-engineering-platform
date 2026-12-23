select
    raw_data:restaurant_id::varchar as restaurant_id,
    raw_data:restaurant_name::varchar as restaurant_name,
    raw_data:cuisine_type::varchar as cuisine_type,
    raw_data:is_active::boolean as is_active,
    raw_data:avg_prep_time_mins::integer as avg_prep_time_mins,

    raw_data:street_address::varchar as street_address,
    raw_data:city::varchar as city,
    raw_data:latitude::number(18, 9) as latitude,
    raw_data:longitude::number(18, 9) as longitude,

    raw_data:created_at::timestamp_ltz as created_at,
    raw_data:updated_at::timestamp_ltz as updated_at,

    source_file,
    source_etag,
    loaded_at
from {{ source('landing', 'postgres_restaurants') }}
