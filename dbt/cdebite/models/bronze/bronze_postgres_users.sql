select
    raw_data:user_id::varchar as user_id,
    raw_data:full_name::varchar as full_name,
    raw_data:email::varchar as email,
    raw_data:phone_number::varchar as phone_number,
    raw_data:city::varchar as city,
    raw_data:account_status::varchar as account_status,

    raw_data:signup_at::timestamp_ltz as signup_at,
    raw_data:updated_at::timestamp_ltz as updated_at,

    source_file,
    source_etag,
    loaded_at
from {{ source('landing', 'postgres_users') }}
