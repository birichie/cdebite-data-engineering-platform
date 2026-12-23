select
    courier_id,
    city,
    vehicle_type,

    created_at,

    convert_timezone('Europe/Lisbon', created_at) as created_at_local,

    source_file,
    source_etag,
    loaded_at

from {{ ref('bronze_postgres_couriers') }}

-- Use the scheduled extract date so a late backfill cannot replace a newer snapshot.
qualify dense_rank() over (
    order by split_part(source_file, '/', 3) desc
) = 1
