select
    restaurant_id,
    restaurant_name,
    cuisine_type,
    is_active,
    avg_prep_time_mins,
    city,
    latitude,
    longitude,

    created_at,
    updated_at,

    convert_timezone('Europe/Lisbon', created_at) as created_at_local,

    source_file,
    source_etag,
    loaded_at

from {{ ref('bronze_postgres_restaurants') }}

qualify row_number() over (
    partition by restaurant_id
    order by updated_at desc nulls last, loaded_at desc, source_file desc
) = 1
