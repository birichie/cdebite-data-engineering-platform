select
    order_item_id,
    order_id,
    item_name,
    item_category,
    quantity,
    unit_price,
    line_total,

    created_at,

    convert_timezone('Europe/Lisbon', created_at) as created_at_local,

    source_file,
    source_etag,
    loaded_at

from {{ ref('bronze_postgres_order_items') }}

-- Use the scheduled extract date so a late backfill cannot replace a newer snapshot.
qualify dense_rank() over (
    order by split_part(source_file, '/', 3) desc
) = 1
