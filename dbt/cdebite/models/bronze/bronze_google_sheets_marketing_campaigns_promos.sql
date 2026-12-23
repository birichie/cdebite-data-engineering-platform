select
    raw_data:campaign_promo_id::varchar as campaign_promo_id,
    raw_data:campaign_name::varchar as campaign_name,
    raw_data:promo_code::varchar as promo_code,
    raw_data:target_city::varchar as target_city,

    raw_data:discount_type::varchar as discount_type,
    raw_data:discount_value::double as discount_value,
    raw_data:min_order_subtotal::double as min_order_subtotal,

    raw_data:start_date::double as start_date,
    raw_data:end_date::double as end_date,

    source_file,
    source_etag,
    loaded_at
from {{ source('landing', 'google_sheets_marketing_campaigns_promos') }}
