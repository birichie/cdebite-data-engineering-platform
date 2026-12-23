select
    payment_id,
    order_id,
    attempt_number,

    payment_method,
    payment_status,
    amount,
    currency,

    created_at,
    updated_at,

    convert_timezone('Europe/Lisbon', created_at) as created_at_local,

    source_file,
    source_etag,
    loaded_at

from {{ ref('bronze_postgres_payments') }}

qualify row_number() over (
    partition by payment_id
    order by updated_at desc nulls last, loaded_at desc, source_file desc
) = 1
