with activity as (
    select signup_at_local::date as day_date from {{ ref('silver_users') }}
    union all
    select placed_at_local::date from {{ ref('silver_orders') }}
    union all
    select delivered_at_local::date from {{ ref('silver_orders') }}
    union all
    select cancelled_at_local::date from {{ ref('silver_orders') }}
    union all
    select created_at_local::date from {{ ref('silver_payments') }}
    union all
    select created_at_local::date from {{ ref('silver_support_refunds_disputes') }}
    union all
    select shift_start_local::date from {{ ref('silver_courier_shifts_incentives') }}
    union all
    select shift_end_local::date from {{ ref('silver_courier_shifts_incentives') }}
    union all
    select event_timestamp_local::date from {{ ref('silver_app_events') }}
    union all
    select ping_timestamp_local::date from {{ ref('silver_driver_gps_pings') }}
    union all
    select start_date from {{ ref('silver_marketing_campaigns_promos') }}
    union all
    select end_date from {{ ref('silver_marketing_campaigns_promos') }}
),

bounds as (
    select min(day_date) as first_day, max(day_date) as last_day
    from activity
),

calendar as (
    select dateadd(day, d.value::int, first_day) as date_day
    from bounds,
    lateral flatten(input => array_generate_range(0, datediff(day, first_day, last_day) + 1)) d
)

select
    date_day,
    year(date_day) as calendar_year,
    quarter(date_day) as calendar_quarter,
    month(date_day) as month_number,
    monthname(date_day) as month_name,
    date_trunc('month', date_day) as month_start,
    dateadd(day, 1 - dayofweekiso(date_day), date_day) as week_start,
    dayname(date_day) as day_name,
    dayofweekiso(date_day) >= 6 as is_weekend
from calendar
