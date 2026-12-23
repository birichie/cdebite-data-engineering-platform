select
    ticket_id,
    lower(regexp_replace(order_id, '^#', '')) as order_id,
    reason,
    status,
    refund_amount::number(18, 2) as refund_amount,
    {{ sheets_timestamp('created_at') }} as created_at_local,

    source_file,
    source_etag,
    loaded_at

from {{ ref('bronze_google_sheets_support_refunds_disputes') }}

qualify dense_rank() over (
    order by split_part(source_file, '/', 3) desc
) = 1