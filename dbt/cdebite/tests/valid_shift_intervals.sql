select shift_id, shift_start_local, shift_end_local
from {{ ref('silver_courier_shifts_incentives') }}
where shift_end_local <= shift_start_local
