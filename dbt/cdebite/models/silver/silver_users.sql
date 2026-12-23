select
    user_id,
    city,
    account_status,

    signup_at,
    updated_at,

    convert_timezone('Europe/Lisbon', signup_at) as signup_at_local,

    source_file,
    source_etag,
    loaded_at

from {{ ref('bronze_postgres_users') }}

qualify row_number() over (
    partition by user_id
    order by updated_at desc nulls last, loaded_at desc, source_file desc
) = 1
