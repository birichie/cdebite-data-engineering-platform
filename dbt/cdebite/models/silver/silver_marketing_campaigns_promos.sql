select
    campaign_promo_id,
    campaign_name,
    upper(trim(promo_code)) as promo_code,
    target_city,
    discount_type,
    discount_value::number(18, 2) as discount_value,
    min_order_subtotal::number(18, 2) as min_order_subtotal,
    dateadd(day, floor(start_date), '1899-12-30'::date) as start_date,
    dateadd(day, floor(end_date), '1899-12-30'::date) as end_date,

    source_file,
    source_etag,
    loaded_at
from {{ ref('bronze_google_sheets_marketing_campaigns_promos') }}

qualify dense_rank() over (
    order by split_part(source_file, '/', 3) desc
) = 1
