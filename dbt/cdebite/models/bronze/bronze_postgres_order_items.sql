select
    raw_data:order_item_id::varchar as order_item_id,
    raw_data:order_id::varchar as order_id,
    raw_data:item_name::varchar as item_name,
    raw_data:item_category::varchar as item_category,

    raw_data:quantity::integer as quantity,
    raw_data:unit_price::number(20, 2) as unit_price,
    raw_data:line_total::number(20, 2) as line_total,
    raw_data:created_at::timestamp_ltz as created_at,

    source_file,
    source_etag,
    loaded_at
from {{ source('landing', 'postgres_order_items') }}
