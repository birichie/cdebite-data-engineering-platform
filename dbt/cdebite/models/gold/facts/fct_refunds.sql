select
    ticket_id,
    order_id,
    created_at_local::date as ticket_date,
    created_at_local,
    reason,
    status,
    refund_amount,
    case when status = 'approved' then refund_amount else 0 end as approved_refund_amount
from {{ ref('silver_support_refunds_disputes') }}
