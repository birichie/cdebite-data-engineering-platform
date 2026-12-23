select
    raw_data:contract_id::varchar as contract_id,
    raw_data:restaurant_id::varchar as restaurant_id,
    raw_data:restaurant_name::varchar as restaurant_name,

    raw_data:commission_pct::double as commission_pct,
    raw_data:onboarding_fee::double as onboarding_fee,

    raw_data:effective_from::double as effective_from,
    raw_data:effective_to::double as effective_to,

    source_file,
    source_etag,
    loaded_at
from {{ source('landing', 'google_sheets_restaurant_commission_contracts') }}
