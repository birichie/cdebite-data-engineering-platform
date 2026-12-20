import boto3
import duckdb
import pyarrow.dataset as ds

from profile_s3 import (
    AWS_PROFILE,
    BUCKET_NAME,
    BASE_PREFIX,
    create_s3_filesystem,
    list_parquet_objects,
)


def create_dataset(s3_client, filesystem, dataset_name):
    """Create a PyArrow dataset from S3 Parquet objects."""

    prefix = f"{BASE_PREFIX}{dataset_name}/"

    file_paths = [
        f"{BUCKET_NAME}/{obj['Key']}"
        for obj in list_parquet_objects(
            s3_client,
            BUCKET_NAME,
            prefix,
        )
    ]

    if not file_paths:
        raise ValueError(f"No Parquet files found for {dataset_name}")

    return ds.dataset(
        file_paths,
        filesystem=filesystem,
        format="parquet",
    )


def run_query(conn, title, query):
    """Execute a profiling query and display the results."""

    print(f"\n{title}")
    conn.sql(query).show()


def profile_app_events(conn):
    """Profile application event records."""

    print("\n" + "=" * 60)
    print("APP EVENTS")
    print("=" * 60)

    run_query(
        conn,
        "1. Record counts and identifier quality",
        """
        SELECT
            COUNT(*) AS total_records,
            COUNT(DISTINCT event_id) AS unique_event_ids,
            COUNT(*) - COUNT(event_id) AS null_event_ids,
            COUNT(event_id) - COUNT(DISTINCT event_id)
                AS duplicate_event_ids
        FROM app_events
        """,
    )

    run_query(
        conn,
        "2. Timestamp coverage",
        """
        SELECT
            MIN(event_timestamp) AS earliest_event,
            MAX(event_timestamp) AS latest_event,
            MIN(ingested_at) AS earliest_ingestion,
            MAX(ingested_at) AS latest_ingestion
        FROM app_events
        """,
    )

    run_query(
        conn,
        "3. Null counts",
        """
        SELECT
            COUNT(*) - COUNT(session_id) AS null_sessions,
            COUNT(*) - COUNT(user_id) AS null_users,
            COUNT(*) - COUNT(order_id) AS null_orders,
            COUNT(*) - COUNT(restaurant_id) AS null_restaurants,
            COUNT(*) - COUNT(event_name) AS null_event_names,
            COUNT(*) - COUNT(event_timestamp) AS null_event_timestamps,
            COUNT(*) - COUNT(ingested_at) AS null_ingestion_timestamps,
            COUNT(*) - COUNT(promo_code) AS null_promo_codes,
            COUNT(*) - COUNT(device_platform) AS null_devices,
            COUNT(*) - COUNT(app_version) AS null_app_versions,
            COUNT(*) - COUNT(city) AS null_cities,
            COUNT(*) - COUNT(event_properties) AS null_event_properties
        FROM app_events
        """,
    )

    run_query(
        conn,
        "4. Event distribution",
        """
        SELECT
            event_name,
            COUNT(*) AS total_events,
            COUNT(DISTINCT session_id) AS unique_sessions,
            COUNT(DISTINCT user_id) AS unique_users,
            ROUND(
                100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2
            ) AS percentage
        FROM app_events
        GROUP BY event_name
        ORDER BY total_events DESC
        """,
    )

    run_query(
        conn,
        "5. Device platform distribution",
        """
        SELECT
            device_platform,
            COUNT(*) AS total_events
        FROM app_events
        GROUP BY device_platform
        ORDER BY total_events DESC
        """,
    )

    run_query(
        conn,
        "6. City distribution",
        """
        SELECT
            city,
            COUNT(*) AS total_events,
            COUNT(DISTINCT user_id) AS unique_users
        FROM app_events
        GROUP BY city
        ORDER BY total_events DESC
        """,
    )

    run_query(
        conn,
        "7. JSON validation",
        """
        SELECT
            COUNT(*) AS total_records,

            COUNT(*) FILTER (
                WHERE event_properties IS NULL
            ) AS null_properties,

            COUNT(*) FILTER (
                WHERE json_valid(event_properties)
            ) AS valid_json,

            COUNT(*) FILTER (
                WHERE NOT json_valid(event_properties)
            ) AS invalid_json

        FROM app_events
        """,
    )

    run_query(
        conn,
        "8. Event ingestion latency",
        """
        WITH latency AS (
            SELECT
                epoch(ingested_at - event_timestamp)
                    AS latency_seconds
            FROM app_events
            WHERE event_timestamp IS NOT NULL
              AND ingested_at IS NOT NULL
        )

        SELECT
            ROUND(MIN(latency_seconds), 2) AS min_seconds,
            ROUND(AVG(latency_seconds), 2) AS avg_seconds,
            ROUND(MEDIAN(latency_seconds), 2) AS median_seconds,
            ROUND(
                quantile_cont(latency_seconds, 0.95), 2
            ) AS p95_seconds,
            ROUND(MAX(latency_seconds), 2) AS max_seconds,

            COUNT(*) FILTER (
                WHERE latency_seconds < 0
            ) AS negative_latency

        FROM latency
        """,
    )

    run_query(
        conn,
        "9. Order ID completeness by event",
        """
        SELECT
            event_name,
            COUNT(*) AS total_events,
            COUNT(order_id) AS populated_order_ids,
            COUNT(*) - COUNT(order_id) AS missing_order_ids,
            COUNT(DISTINCT order_id) AS unique_order_ids
        FROM app_events
        GROUP BY event_name
        ORDER BY total_events DESC
        """,
    )

    run_query(
        conn,
        "10. Session funnel completeness",
        """
        WITH sessions AS (
            SELECT
                session_id,

                MAX(CASE
                    WHEN event_name = 'app_opened'
                    THEN 1 ELSE 0
                END) AS opened,

                MAX(CASE
                    WHEN event_name = 'restaurant_viewed'
                    THEN 1 ELSE 0
                END) AS viewed,

                MAX(CASE
                    WHEN event_name = 'item_added'
                    THEN 1 ELSE 0
                END) AS added,

                MAX(CASE
                    WHEN event_name = 'checkout_started'
                    THEN 1 ELSE 0
                END) AS checkout,

                MAX(CASE
                    WHEN event_name = 'order_placed'
                    THEN 1 ELSE 0
                END) AS ordered

            FROM app_events
            WHERE session_id IS NOT NULL
            GROUP BY session_id
        )

        SELECT
            COUNT(*) AS total_sessions,

            COUNT(*) FILTER (
                WHERE opened = 1
                  AND viewed = 1
                  AND added = 1
                  AND checkout = 1
                  AND ordered = 1
            ) AS complete_sessions,

            COUNT(*) FILTER (
                WHERE opened = 1 AND ordered = 0
            ) AS opened_without_order,

            COUNT(*) FILTER (
                WHERE ordered = 1 AND opened = 0
            ) AS ordered_without_open,

            COUNT(*) FILTER (
                WHERE ordered = 1 AND checkout = 0
            ) AS ordered_without_checkout

        FROM sessions
        """,
    )


def profile_gps_pings(conn):
    """Profile courier GPS records."""

    print("\n" + "=" * 60)
    print("DRIVER GPS PINGS")
    print("=" * 60)

    run_query(
        conn,
        "1. Record counts and identifier quality",
        """
        SELECT
            COUNT(*) AS total_records,
            COUNT(DISTINCT ping_id) AS unique_ping_ids,
            COUNT(*) - COUNT(ping_id) AS null_ping_ids,
            COUNT(ping_id) - COUNT(DISTINCT ping_id)
                AS duplicate_ping_ids
        FROM driver_gps_pings
        """,
    )

    run_query(
        conn,
        "2. Timestamp coverage",
        """
        SELECT
            MIN(ping_timestamp) AS earliest_ping,
            MAX(ping_timestamp) AS latest_ping,
            MIN(received_at) AS earliest_receipt,
            MAX(received_at) AS latest_receipt
        FROM driver_gps_pings
        """,
    )

    run_query(
        conn,
        "3. Null counts",
        """
        SELECT
            COUNT(*) - COUNT(courier_id) AS null_couriers,
            COUNT(*) - COUNT(order_id) AS null_orders,
            COUNT(*) - COUNT(ping_timestamp) AS null_ping_timestamps,
            COUNT(*) - COUNT(received_at) AS null_receipt_timestamps,
            COUNT(*) - COUNT(latitude) AS null_latitude,
            COUNT(*) - COUNT(longitude) AS null_longitude,
            COUNT(*) - COUNT(speed_kmh) AS null_speed,
            COUNT(*) - COUNT(heading_deg) AS null_heading,
            COUNT(*) - COUNT(accuracy_m) AS null_accuracy,
            COUNT(*) - COUNT(courier_status) AS null_status,
            COUNT(*) - COUNT(battery_pct) AS null_battery
        FROM driver_gps_pings
        """,
    )

    run_query(
        conn,
        "4. Courier status distribution",
        """
        SELECT
            courier_status,
            COUNT(*) AS total_pings,
            COUNT(DISTINCT courier_id) AS unique_couriers,
            ROUND(
                100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2
            ) AS percentage
        FROM driver_gps_pings
        GROUP BY courier_status
        ORDER BY total_pings DESC
        """,
    )

    run_query(
        conn,
        "5. GPS data validation",
        """
        SELECT
            COUNT(*) FILTER (
                WHERE latitude NOT BETWEEN -90 AND 90
            ) AS invalid_latitude,

            COUNT(*) FILTER (
                WHERE longitude NOT BETWEEN -180 AND 180
            ) AS invalid_longitude,

            COUNT(*) FILTER (
                WHERE speed_kmh < 0
            ) AS negative_speed,

            COUNT(*) FILTER (
                WHERE battery_pct NOT BETWEEN 0 AND 100
            ) AS invalid_battery,

            COUNT(*) FILTER (
                WHERE heading_deg < 0 OR heading_deg >= 360
            ) AS invalid_heading,

            COUNT(*) FILTER (
                WHERE accuracy_m < 0
            ) AS negative_accuracy

        FROM driver_gps_pings
        """,
    )

    run_query(
        conn,
        "6. GPS measurement ranges",
        """
        SELECT
            MIN(latitude) AS min_latitude,
            MAX(latitude) AS max_latitude,
            MIN(longitude) AS min_longitude,
            MAX(longitude) AS max_longitude,
            ROUND(MIN(speed_kmh), 2) AS min_speed,
            ROUND(AVG(speed_kmh), 2) AS avg_speed,
            ROUND(MAX(speed_kmh), 2) AS max_speed,
            MIN(battery_pct) AS min_battery,
            MAX(battery_pct) AS max_battery
        FROM driver_gps_pings
        """,
    )

    run_query(
        conn,
        "7. GPS receipt latency",
        """
        WITH latency AS (
            SELECT
                epoch(received_at - ping_timestamp)
                    AS latency_seconds
            FROM driver_gps_pings
            WHERE ping_timestamp IS NOT NULL
              AND received_at IS NOT NULL
        )

        SELECT
            ROUND(MIN(latency_seconds), 2) AS min_seconds,
            ROUND(AVG(latency_seconds), 2) AS avg_seconds,
            ROUND(MEDIAN(latency_seconds), 2) AS median_seconds,
            ROUND(
                quantile_cont(latency_seconds, 0.95), 2
            ) AS p95_seconds,
            ROUND(MAX(latency_seconds), 2) AS max_seconds,

            COUNT(*) FILTER (
                WHERE latency_seconds < 0
            ) AS negative_latency

        FROM latency
        """,
    )

    run_query(
        conn,
        "8. GPS duplicate classification",
        """
        WITH duplicate_groups AS (
            SELECT
                ping_id,
                COUNT(*) AS occurrences,

                COUNT(
                    DISTINCT (
                        courier_id,
                        order_id,
                        ping_timestamp,
                        latitude,
                        longitude,
                        speed_kmh,
                        heading_deg,
                        accuracy_m,
                        courier_status,
                        battery_pct
                    )
                ) AS payload_versions,

                COUNT(DISTINCT received_at)
                    AS receipt_versions

            FROM driver_gps_pings
            WHERE ping_id IS NOT NULL
            GROUP BY ping_id
            HAVING COUNT(*) > 1
        )

        SELECT
            CASE
                WHEN payload_versions = 1
                    AND receipt_versions = 1
                    THEN 'exact_duplicate'

                WHEN payload_versions = 1
                    AND receipt_versions > 1
                    THEN 'possible_retry'

                ELSE 'conflicting_payload'
            END AS duplicate_type,

            COUNT(*) AS affected_ping_ids,
            SUM(occurrences) AS total_records,
            SUM(occurrences - 1) AS excess_records

        FROM duplicate_groups
        GROUP BY 1
        ORDER BY affected_ping_ids DESC
        """,
    )

    run_query(
        conn,
        "9. Invalid heading distribution",
        """
        SELECT
            heading_deg,
            COUNT(*) AS occurrences
        FROM driver_gps_pings
        WHERE heading_deg < 0
           OR heading_deg >= 360
        GROUP BY heading_deg
        ORDER BY occurrences DESC
        """,
    )


def main():
    """Connect to S3 and run source quality checks."""

    session = boto3.Session(profile_name=AWS_PROFILE)

    s3_client = session.client("s3")

    filesystem = create_s3_filesystem(session)

    app_events = create_dataset(
        s3_client,
        filesystem,
        "app_events",
    )

    driver_gps_pings = create_dataset(
        s3_client,
        filesystem,
        "driver_gps_pings",
    )

    with duckdb.connect(":memory:") as conn:

        conn.execute("SET TimeZone = 'UTC'")

        # Register the remote Arrow datasets
        conn.register("app_events_source", app_events)
        conn.register("gps_pings_source", driver_gps_pings)

        # Materialise once to avoid repeated S3 reads
        conn.execute("""
            CREATE TEMP TABLE app_events AS
            SELECT * FROM app_events_source
        """)

        conn.execute("""
            CREATE TEMP TABLE driver_gps_pings AS
            SELECT * FROM gps_pings_source
        """)

        profile_app_events(conn)
        profile_gps_pings(conn)


if __name__ == "__main__":
    main()