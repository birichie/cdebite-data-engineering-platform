select
    contract_id,
    restaurant_id,
    commission_pct,
    onboarding_fee,
    effective_from,
    effective_to
from {{ ref('silver_restaurant_commission_contracts') }}
