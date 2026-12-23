select
    raw_data:ticket_id::varchar as ticket_id,
    raw_data:order_id::varchar as order_id,
    raw_data:reason::varchar as reason,
    raw_data:status::varchar as status,
    raw_data:refund_amount::double as refund_amount,
    raw_data:created_at::double as created_at,

    source_file,
    source_etag,
    loaded_at
from {{ source('landing', 'google_sheets_support_refunds_disputes') }}
