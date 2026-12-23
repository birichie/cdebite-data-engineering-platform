select
    user_id as customer_id,
    city,
    account_status,
    signup_at_local,
    signup_at_local::date as signup_date
from {{ ref('silver_users') }}
