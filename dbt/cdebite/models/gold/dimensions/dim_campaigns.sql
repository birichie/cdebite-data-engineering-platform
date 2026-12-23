select
    campaign_promo_id,
    campaign_name,
    promo_code,
    target_city,
    discount_type,
    discount_value,
    min_order_subtotal,
    start_date,
    end_date
from {{ ref('silver_marketing_campaigns_promos') }}
