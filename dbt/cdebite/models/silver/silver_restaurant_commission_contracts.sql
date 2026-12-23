select
    contract_id,
    restaurant_id,
    restaurant_name,
    commission_pct::number(9, 4) as commission_pct,
    onboarding_fee::number(18, 2) as onboarding_fee,
    dateadd(day, floor(effective_from), '1899-12-30'::date) as effective_from,
    dateadd(day, floor(effective_to), '1899-12-30'::date) as effective_to,

    source_file,
    source_etag,
    loaded_at
from {{ ref('bronze_google_sheets_restaurant_commission_contracts') }}

qualify dense_rank() over (
    order by split_part(source_file, '/', 3) desc
) = 1
