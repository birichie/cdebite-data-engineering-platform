-- Timestamp coverage and update behaviour

SELECT
    'users' AS table_name,
    COUNT(*) AS total_records,
    MIN(signup_at) AS earliest_record,
    MAX(signup_at) AS latest_record,
    MAX(updated_at) AS latest_update,
    COUNT(*) FILTER (WHERE updated_at > signup_at) AS updated_records,
    COUNT(*) FILTER (WHERE updated_at < signup_at) AS invalid_updates
FROM cde_capstone_project.users

UNION ALL

SELECT
    'restaurants',
    COUNT(*),
    MIN(created_at),
    MAX(created_at),
    MAX(updated_at),
    COUNT(*) FILTER (WHERE updated_at > created_at),
    COUNT(*) FILTER (WHERE updated_at < created_at)
FROM cde_capstone_project.restaurants

UNION ALL

SELECT
    'orders',
    COUNT(*),
    MIN(placed_at),
    MAX(placed_at),
    MAX(updated_at),
    COUNT(*) FILTER (WHERE updated_at > placed_at),
    COUNT(*) FILTER (WHERE updated_at < placed_at)
FROM cde_capstone_project.orders

UNION ALL

SELECT
    'payments',
    COUNT(*),
    MIN(created_at),
    MAX(created_at),
    MAX(updated_at),
    COUNT(*) FILTER (WHERE updated_at > created_at),
    COUNT(*) FILTER (WHERE updated_at < created_at)
FROM cde_capstone_project.payments;


-- Timestamp coverage for tables without updated_at

SELECT
    'couriers' AS table_name,
    COUNT(*) AS total_records,
    MIN(created_at) AS earliest_record,
    MAX(created_at) AS latest_record
FROM cde_capstone_project.couriers

UNION ALL

SELECT
    'order_items',
    COUNT(*),
    MIN(created_at),
    MAX(created_at)
FROM cde_capstone_project.order_items;


-- Order lifecycle

SELECT
    order_status,
    COUNT(*) AS total_orders,
    COUNT(*) FILTER (WHERE courier_id IS NULL) AS missing_courier,
    COUNT(*) FILTER (WHERE preparing_at IS NULL) AS missing_preparation,
    COUNT(*) FILTER (WHERE picked_up_at IS NULL) AS missing_pickup,
    COUNT(*) FILTER (WHERE delivered_at IS NULL) AS missing_delivery,
    COUNT(*) FILTER (WHERE cancelled_at IS NULL) AS missing_cancellation
FROM cde_capstone_project.orders
GROUP BY order_status
ORDER BY total_orders DESC;


-- Order amount reconciliation

SELECT
    order_status,
    COUNT(*) AS total_orders,

    COUNT(*) FILTER (
        WHERE subtotal_amount < 0
    ) AS negative_subtotals,

    COUNT(*) FILTER (
        WHERE delivery_fee < 0
    ) AS negative_delivery_fees,

    COUNT(*) FILTER (
        WHERE discount_amount < 0
    ) AS negative_discounts,

    COUNT(*) FILTER (
        WHERE total_amount < 0
    ) AS negative_totals,

    COUNT(*) FILTER (
        WHERE total_amount <>
              subtotal_amount + delivery_fee - discount_amount
    ) AS amount_mismatches,

    COUNT(*) FILTER (
        WHERE promo_code IS NOT NULL
          AND discount_amount = 0
    ) AS promo_without_discount,

    COUNT(*) FILTER (
        WHERE promo_code IS NULL
          AND discount_amount > 0
    ) AS discount_without_promo

FROM cde_capstone_project.orders
GROUP BY order_status
ORDER BY total_orders DESC;


-- Order item validation

SELECT
    COUNT(*) AS total_items,

    COUNT(*) FILTER (
        WHERE quantity <= 0
    ) AS invalid_quantities,

    COUNT(*) FILTER (
        WHERE unit_price < 0
    ) AS negative_unit_prices,

    COUNT(*) FILTER (
        WHERE line_total < 0
    ) AS negative_line_totals,

    COUNT(*) FILTER (
        WHERE line_total <> quantity * unit_price
    ) AS line_total_mismatches,

    COUNT(*) FILTER (
        WHERE item_category IS NULL
    ) AS missing_categories,

    COUNT(DISTINCT order_id) AS distinct_orders

FROM cde_capstone_project.order_items;


-- Order subtotal reconciliation

WITH item_totals AS (
    SELECT
        order_id,
        SUM(line_total) AS calculated_subtotal
    FROM cde_capstone_project.order_items
    GROUP BY order_id
)

SELECT
    o.order_status,
    COUNT(*) AS total_orders,

    COUNT(*) FILTER (
        WHERE i.order_id IS NULL
    ) AS orders_without_items,

    COUNT(*) FILTER (
        WHERE o.subtotal_amount <> i.calculated_subtotal
    ) AS subtotal_mismatches

FROM cde_capstone_project.orders AS o
LEFT JOIN item_totals AS i
    ON o.order_id = i.order_id

GROUP BY o.order_status
ORDER BY total_orders DESC;


-- Payment status distribution

SELECT
    payment_status,
    COUNT(*) AS total_records,
    COUNT(DISTINCT order_id) AS distinct_orders,
    COUNT(DISTINCT payment_id) AS distinct_payments,
    SUM(amount) AS total_amount,
    MIN(amount) AS min_amount,
    MAX(amount) AS max_amount,

    COUNT(*) FILTER (
        WHERE provider_txn_ref IS NULL
    ) AS missing_transaction_refs

FROM cde_capstone_project.payments
GROUP BY payment_status
ORDER BY total_records DESC;


-- Payment attempts per order

WITH payment_attempts AS (
    SELECT
        order_id,
        COUNT(*) AS payment_records,
        COUNT(DISTINCT attempt_number) AS distinct_attempts,
        MAX(attempt_number) AS max_attempt
    FROM cde_capstone_project.payments
    GROUP BY order_id
)

SELECT
    payment_records,
    distinct_attempts,
    max_attempt,
    COUNT(*) AS total_orders
FROM payment_attempts
GROUP BY
    payment_records,
    distinct_attempts,
    max_attempt
ORDER BY
    payment_records,
    distinct_attempts,
    max_attempt;


-- Payment methods and currency

SELECT
    payment_method,
    currency,
    COUNT(*) AS total_payments,
    COUNT(DISTINCT order_id) AS distinct_orders,

    COUNT(*) FILTER (
        WHERE amount < 0
    ) AS negative_amounts,

    COUNT(*) FILTER (
        WHERE amount = 0
    ) AS zero_amounts

FROM cde_capstone_project.payments
GROUP BY payment_method, currency
ORDER BY total_payments DESC;


-- Order and payment reconciliation

SELECT
    o.order_status,
    p.payment_status,
    p.attempt_number,
    COUNT(p.payment_id) AS payment_records,
    COUNT(*) FILTER (WHERE p.order_id IS NULL) AS missing_payments,
    COUNT(DISTINCT o.order_id) AS distinct_orders,

    COUNT(*) FILTER (
        WHERE p.order_id IS NOT NULL
          AND (p.amount IS NULL OR p.amount IS DISTINCT FROM o.total_amount)
    ) AS amount_mismatches

FROM cde_capstone_project.orders AS o
LEFT JOIN cde_capstone_project.payments AS p
    ON o.order_id = p.order_id

GROUP BY
    o.order_status,
    p.payment_status,
    p.attempt_number

ORDER BY
    o.order_status,
    p.attempt_number,
    p.payment_status;


-- One result per status. Failed attempts can precede a successful payment.
WITH by_order AS (
    SELECT
        o.order_id,
        o.order_status,
        COUNT(p.order_id) AS attempts,
        COUNT(*) FILTER (WHERE p.payment_status = 'succeeded') AS successes
    FROM cde_capstone_project.orders AS o
    LEFT JOIN cde_capstone_project.payments AS p ON p.order_id = o.order_id
    GROUP BY o.order_id, o.order_status
)
SELECT
    order_status,
    COUNT(*) AS orders,
    COUNT(*) FILTER (WHERE attempts = 0) AS missing_payments,
    COUNT(*) FILTER (WHERE successes > 1) AS multiple_successes,
    COUNT(*) FILTER (
        WHERE successes <> CASE WHEN order_status = 'cancelled' THEN 0 ELSE 1 END
    ) AS unexpected_success_count
FROM by_order
GROUP BY order_status
ORDER BY order_status;


-- User data quality

SELECT
    COUNT(*) AS total_users,
    COUNT(DISTINCT user_id) AS unique_users,

    COUNT(*) - COUNT(DISTINCT LOWER(TRIM(email)))
        AS duplicate_emails,

    COUNT(*) FILTER (
        WHERE email NOT LIKE '%_@_%._%'
    ) AS invalid_email_format,

    COUNT(*) FILTER (
        WHERE phone_number IS NULL
    ) AS missing_phone_numbers,

    COUNT(*) FILTER (
        WHERE TRIM(city) = ''
    ) AS empty_cities

FROM cde_capstone_project.users;


-- User account status distribution

SELECT
    city,
    account_status,
    COUNT(*) AS total_users
FROM cde_capstone_project.users
GROUP BY city, account_status
ORDER BY city, total_users DESC;


-- Restaurant data quality

SELECT
    COUNT(*) AS total_restaurants,
    COUNT(DISTINCT restaurant_id) AS unique_restaurants,

    COUNT(*) FILTER (
        WHERE is_active
    ) AS active_restaurants,

    COUNT(*) FILTER (
        WHERE NOT is_active
    ) AS inactive_restaurants,

    COUNT(*) FILTER (
        WHERE latitude IS NULL
           OR longitude IS NULL
    ) AS missing_coordinates,

    COUNT(*) FILTER (
        WHERE avg_prep_time_mins IS NULL
    ) AS missing_prep_times,

    COUNT(*) FILTER (
        WHERE avg_prep_time_mins <= 0
    ) AS invalid_prep_times,

    MIN(avg_prep_time_mins) AS min_prep_time,
    MAX(avg_prep_time_mins) AS max_prep_time

FROM cde_capstone_project.restaurants;


-- Restaurant distribution

SELECT
    city,
    COUNT(*) AS total_restaurants,
    COUNT(DISTINCT cuisine_type) AS cuisine_types,
    COUNT(*) FILTER (WHERE is_active) AS active_restaurants
FROM cde_capstone_project.restaurants
GROUP BY city
ORDER BY total_restaurants DESC;


-- Courier distribution

SELECT
    city,
    vehicle_type,
    COUNT(*) AS total_couriers,

    COUNT(*) FILTER (
        WHERE phone_number IS NULL
    ) AS missing_phone_numbers

FROM cde_capstone_project.couriers
GROUP BY city, vehicle_type
ORDER BY city, total_couriers DESC;


-- Referential integrity

SELECT
    COUNT(*) AS total_orders,

    COUNT(*) FILTER (
        WHERE u.user_id IS NULL
    ) AS orphan_users,

    COUNT(*) FILTER (
        WHERE r.restaurant_id IS NULL
    ) AS orphan_restaurants,

    COUNT(*) FILTER (
        WHERE o.courier_id IS NOT NULL
          AND c.courier_id IS NULL
    ) AS orphan_couriers

FROM cde_capstone_project.orders AS o

LEFT JOIN cde_capstone_project.users AS u
    ON o.user_id = u.user_id

LEFT JOIN cde_capstone_project.restaurants AS r
    ON o.restaurant_id = r.restaurant_id

LEFT JOIN cde_capstone_project.couriers AS c
    ON o.courier_id = c.courier_id;
