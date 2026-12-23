select
    raw_data:payment_id::varchar as payment_id,
    raw_data:order_id::varchar as order_id,
    raw_data:attempt_number::integer as attempt_number,
    raw_data:provider_txn_ref::varchar as provider_txn_ref,

    raw_data:payment_method::varchar as payment_method,
    raw_data:payment_status::varchar as payment_status,
    raw_data:amount::number(20, 2) as amount,
    raw_data:currency::varchar as currency,

    raw_data:created_at::timestamp_ltz as created_at,
    raw_data:updated_at::timestamp_ltz as updated_at,

    source_file,
    source_etag,
    loaded_at
from {{ source('landing', 'postgres_payments') }}
