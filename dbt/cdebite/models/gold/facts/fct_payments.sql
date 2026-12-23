select
    payment_id,
    order_id,
    created_at_local::date as payment_date,
    created_at_local,
    attempt_number,
    payment_method,
    payment_status,
    currency,
    amount as attempted_amount,
    case when payment_status = 'succeeded' then amount else 0 end as paid_amount
from {{ ref('silver_payments') }}
