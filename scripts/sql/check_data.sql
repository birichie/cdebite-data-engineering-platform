-- How many GPS observations share an ID?
select
    count(*) as total_pings,
    count(distinct ping_id) as unique_pings,
    count(ping_id) - count(distinct ping_id) as extra_pings
from cdebite_dev.bronze.bronze_s3_driver_gps_pings;

-- Do the cleaned refund references match an order?
select
    count(*) as tickets,
    count(o.order_id) as matched,
    count(*) - count(o.order_id) as unmatched
from cdebite_dev.silver.silver_support_refunds_disputes r
left join cdebite_dev.silver.silver_orders o on r.order_id = o.order_id;

-- Return orders with missing items or a subtotal mismatch.
with items as (
    select order_id, sum(line_total) as item_total
    from cdebite_dev.silver.silver_order_items
    group by order_id
)
select o.order_id, o.subtotal_amount, i.item_total
from cdebite_dev.silver.silver_orders o
left join items i on o.order_id = i.order_id
where i.item_total is null
   or o.subtotal_amount is null
   or i.item_total <> o.subtotal_amount;
