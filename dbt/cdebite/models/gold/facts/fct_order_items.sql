select
    order_item_id,
    order_id,
    item_name,
    item_category,
    quantity,
    unit_price,
    line_total
from {{ ref('silver_order_items') }}
