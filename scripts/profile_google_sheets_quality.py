import duckdb
import pyarrow as pa

from profile_google_sheets import SPREADSHEETS, create_sheets_client, read_sheet


def load_spreadsheet(service, spreadsheet_id):
    values = read_sheet(service, spreadsheet_id, "Sheet1")
    if len(values) < 2:
        raise ValueError("Spreadsheet contains no data records.")

    headers = [str(value).strip() for value in values[0]]
    if not headers or not all(headers) or len(set(headers)) != len(headers):
        raise ValueError("Expected unique, non-empty column names.")

    records = []
    for row in values[1:]:
        if not any(value is not None and str(value).strip() for value in row):
            continue

        if len(row) > len(headers):
            raise ValueError("Row contains more values than headers.")

        padded_row = row + [None] * (len(headers) - len(row))

        record = {
            header: str(value) if value not in (None, "") else None
            for header, value in zip(headers, padded_row)
        }

        records.append(record)

    if not records:
        raise ValueError("Spreadsheet contains no populated records.")
    return pa.Table.from_pylist(records)


def profile_courier_shifts(con):
    print("\n===== COURIER SHIFTS =====")

    con.sql("""
        SELECT
            COUNT(*) AS total_shifts,
            COUNT(DISTINCT shift_id) AS unique_shifts,
            COUNT(shift_id) - COUNT(DISTINCT shift_id)
                AS duplicate_shifts,
            COUNT(*) FILTER (
                WHERE shift_id IS NULL
            ) AS missing_shift_ids,
            COUNT(DISTINCT courier_id) AS unique_couriers,
            COUNT(*) FILTER (
                WHERE courier_id IS NULL
            ) AS missing_couriers
        FROM courier_shifts_incentives
    """).show()

    con.sql("""
        SELECT
            COUNT(*) FILTER (
                WHERE TRY_CAST(shift_start_ts AS DOUBLE) IS NULL
                   OR TRY_CAST(shift_end_ts AS DOUBLE) IS NULL
            ) AS invalid_timestamps,

            COUNT(*) FILTER (
                WHERE TRY_CAST(shift_end_ts AS DOUBLE)
                   <= TRY_CAST(shift_start_ts AS DOUBLE)
            ) AS invalid_shift_durations,

            MIN(TRY_CAST(base_hourly_rate AS DECIMAL(12,2)))
                AS min_hourly_rate,

            MAX(TRY_CAST(base_hourly_rate AS DECIMAL(12,2)))
                AS max_hourly_rate,

            MIN(TRY_CAST(peak_bonus_per_order AS DECIMAL(12,2)))
                AS min_bonus,

            MAX(TRY_CAST(peak_bonus_per_order AS DECIMAL(12,2)))
                AS max_bonus

        FROM courier_shifts_incentives
    """).show()

    con.sql("""
        WITH shifts AS (
            SELECT
                courier_id,
                TRY_CAST(shift_start_ts AS DOUBLE) AS shift_start,
                TRY_CAST(shift_end_ts AS DOUBLE) AS shift_end
            FROM courier_shifts_incentives
        ),

        previous_shifts AS (
            SELECT
                *,
                MAX(shift_end) OVER (
                    PARTITION BY courier_id
                    ORDER BY shift_start, shift_end
                    ROWS BETWEEN UNBOUNDED PRECEDING
                    AND 1 PRECEDING
                ) AS previous_end
            FROM shifts
            WHERE courier_id IS NOT NULL
              AND shift_end > shift_start
        )

        SELECT
            COUNT(*) FILTER (
                WHERE shift_start < previous_end
            ) AS overlapping_shifts
        FROM previous_shifts
    """).show()


def profile_marketing_campaigns(con):
    print("\n===== MARKETING CAMPAIGNS =====")

    con.sql("""
        SELECT
            COUNT(*) AS total_campaigns,
            COUNT(DISTINCT campaign_promo_id) AS unique_campaigns,
            COUNT(DISTINCT promo_code) AS unique_promo_codes,

            COUNT(*) FILTER (
                WHERE campaign_promo_id IS NULL
            ) AS missing_campaign_ids,

            COUNT(*) FILTER (
                WHERE promo_code IS NULL
            ) AS missing_promo_codes,

            COUNT(*) FILTER (
                WHERE TRY_CAST(start_date AS DOUBLE) IS NULL
                   OR TRY_CAST(end_date AS DOUBLE) IS NULL
                   OR TRY_CAST(end_date AS DOUBLE)
                      < TRY_CAST(start_date AS DOUBLE)
            ) AS invalid_campaign_dates

        FROM marketing_campaigns_promos
    """).show()

    con.sql("""
        SELECT
            discount_type,
            COUNT(*) AS campaigns,
            COUNT(DISTINCT UPPER(TRIM(promo_code))) AS normalised_codes,
            COUNT(*) FILTER (WHERE promo_code <> UPPER(promo_code)) AS mixed_or_lower
        FROM marketing_campaigns_promos
        GROUP BY discount_type
        ORDER BY discount_type
    """).show()


def profile_restaurant_contracts(con):
    print("\n===== RESTAURANT CONTRACTS =====")

    con.sql("""
        SELECT
            COUNT(*) AS total_contracts,
            COUNT(DISTINCT contract_id) AS unique_contracts,
            COUNT(DISTINCT restaurant_id) AS unique_restaurants,

            COUNT(*) FILTER (
                WHERE contract_id IS NULL
            ) AS missing_contract_ids,

            COUNT(*) FILTER (
                WHERE restaurant_id IS NULL
            ) AS missing_restaurants,

            COUNT(*) FILTER (
                WHERE effective_to IS NULL
            ) AS open_ended_contracts,

            MIN(TRY_CAST(commission_pct AS DECIMAL(10,4)))
                AS min_commission,

            MAX(TRY_CAST(commission_pct AS DECIMAL(10,4)))
                AS max_commission

        FROM restaurant_commission_contracts
    """).show()

    con.sql("""
        WITH contract_counts AS (
            SELECT
                restaurant_id,
                COUNT(*) AS contracts_per_restaurant
            FROM restaurant_commission_contracts
            WHERE restaurant_id IS NOT NULL
            GROUP BY restaurant_id
        )

        SELECT
            contracts_per_restaurant,
            COUNT(*) AS total_restaurants
        FROM contract_counts
        GROUP BY contracts_per_restaurant
        ORDER BY contracts_per_restaurant
    """).show()

    con.sql("""
        SELECT
            COUNT(*) FILTER (
                WHERE TRY_CAST(effective_from AS DOUBLE) IS NULL
                   OR (
                       effective_to IS NOT NULL
                       AND TRY_CAST(effective_to AS DOUBLE) IS NULL
                   )
            ) AS invalid_date_values,

            COUNT(*) FILTER (
                WHERE TRY_CAST(effective_to AS DOUBLE)
                    < TRY_CAST(effective_from AS DOUBLE)
            ) AS invalid_date_ranges,

            COUNT(*) FILTER (
                WHERE TRY_CAST(commission_pct AS DECIMAL(10,4)) IS NULL
                   OR TRY_CAST(commission_pct AS DECIMAL(10,4))
                      NOT BETWEEN 0 AND 100
            ) AS invalid_commissions,

            COUNT(*) FILTER (
                WHERE TRY_CAST(onboarding_fee AS DECIMAL(12,2)) < 0
            ) AS negative_onboarding_fees

        FROM restaurant_commission_contracts
    """).show()

    con.sql("""
        WITH contracts AS (
            SELECT
                restaurant_id,
                TRY_CAST(effective_from AS DOUBLE) AS start_date,
                TRY_CAST(effective_to AS DOUBLE) AS end_date
            FROM restaurant_commission_contracts
        ),

        contract_periods AS (
            SELECT
                *,
                LAG(end_date) OVER (
                    PARTITION BY restaurant_id
                    ORDER BY start_date
                ) AS previous_end
            FROM contracts
            WHERE restaurant_id IS NOT NULL
        )

        SELECT
            COUNT(*) FILTER (
                WHERE start_date < previous_end
            ) AS overlapping_dates,

            COUNT(*) FILTER (
                WHERE start_date = previous_end
            ) AS same_day_boundaries,

            COUNT(*) FILTER (
                WHERE start_date = previous_end + 1
            ) AS consecutive_dates,

            COUNT(*) FILTER (
                WHERE start_date > previous_end + 1
            ) AS date_gaps

        FROM contract_periods
    """).show()


def profile_support_refunds(con):
    print("\n===== SUPPORT REFUNDS AND DISPUTES =====")

    con.sql("""
        SELECT
            COUNT(*) AS total_tickets,
            COUNT(DISTINCT ticket_id) AS unique_tickets,
            COUNT(DISTINCT order_id) AS unique_orders,

            COUNT(*) FILTER (
                WHERE ticket_id IS NULL
            ) AS missing_ticket_ids,

            COUNT(*) FILTER (
                WHERE order_id IS NULL
            ) AS missing_order_ids,

            COUNT(*) FILTER (
                WHERE TRY_CAST(refund_amount AS DECIMAL(12,2)) IS NULL
            ) AS missing_or_invalid_refunds,

            COUNT(*) FILTER (
                WHERE TRY_CAST(refund_amount AS DECIMAL(12,2)) < 0
            ) AS negative_refunds,

            COUNT(*) FILTER (
                WHERE TRY_CAST(created_at AS DOUBLE) IS NULL
            ) AS invalid_timestamps

        FROM support_refunds_disputes
    """).show()

    con.sql("""
        SELECT
            status,
            COUNT(*) AS total_tickets,
            COUNT(DISTINCT order_id) AS distinct_orders,

            MIN(TRY_CAST(refund_amount AS DECIMAL(12,2)))
                AS min_refund,

            MAX(TRY_CAST(refund_amount AS DECIMAL(12,2)))
                AS max_refund

        FROM support_refunds_disputes
        GROUP BY status
        ORDER BY total_tickets DESC
    """).show()

    con.sql("""
        SELECT
            reason,
            COUNT(*) AS total_tickets
        FROM support_refunds_disputes
        GROUP BY reason
        ORDER BY total_tickets DESC
    """).show()

    con.sql("""
        WITH ticket_counts AS (
            SELECT
                order_id,
                COUNT(*) AS tickets_per_order
            FROM support_refunds_disputes
            WHERE order_id IS NOT NULL
            GROUP BY order_id
        )

        SELECT
            tickets_per_order,
            COUNT(*) AS total_orders
        FROM ticket_counts
        GROUP BY tickets_per_order
        ORDER BY tickets_per_order
    """).show()


def main():
    service = create_sheets_client()

    with duckdb.connect(":memory:") as con:
        for dataset_name, spreadsheet_id in SPREADSHEETS.items():
            print(f"Loading {dataset_name}...")

            if not spreadsheet_id.strip():
                raise ValueError(f"Missing spreadsheet ID for {dataset_name}")
            table = load_spreadsheet(service, spreadsheet_id)

            con.register(dataset_name, table)

        profile_courier_shifts(con)
        profile_marketing_campaigns(con)
        profile_restaurant_contracts(con)
        profile_support_refunds(con)


if __name__ == "__main__":
    main()
