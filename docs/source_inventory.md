# Source inventory

## S3

Source bucket: `s3://cde-capstone-project/cdebite/` (eu-central-1)

Both datasets are Snappy-compressed Parquet files partitioned by
year, month and day. The current extract covers October 2026.

| Dataset | Files | Rows | Columns | Size |
|---|---:|---:|---:|---:|
| app_events | 31 | 77,490 | 13 | 6.42 MiB |
| driver_gps_pings | 31 | 80,073 | 12 | 7.13 MiB |

File counts and sizes match the S3 listings. Row counts are from
the Parquet footers. No schema differences across files within
either dataset.

### Partition structure

```text
cdebite/
├── app_events/
│   └── year=2026/month=10/day=01/part-000.snappy.parquet
└── driver_gps_pings/
    └── year=2026/month=10/day=01/part-000.snappy.parquet
```

`year`, `month` and `day` aren't in the Parquet files. We'll need
to extract them from the object key if required downstream.

### app_events

One row per recorded application event. Expected key is `event_id`.

| Column | Type |
|---|---|
| event_id | large_string |
| session_id | large_string |
| user_id | large_string |
| order_id | large_string |
| restaurant_id | large_string |
| event_name | large_string |
| event_timestamp | timestamp[us, tz=UTC] |
| ingested_at | timestamp[us, tz=UTC] |
| promo_code | large_string |
| device_platform | large_string |
| app_version | large_string |
| city | large_string |
| event_properties | large_string |

The spec describes `event_properties` as nested JSON, but it
comes through as a string. Need to check how consistently it's
formatted before parsing it in dbt.

### driver_gps_pings

One row per GPS ping. Expected key is `ping_id`.

| Column | Type |
|---|---|
| ping_id | large_string |
| courier_id | large_string |
| order_id | large_string |
| ping_timestamp | timestamp[us, tz=UTC] |
| received_at | timestamp[us, tz=UTC] |
| latitude | double |
| longitude | double |
| speed_kmh | double |
| heading_deg | double |
| accuracy_m | double |
| courier_status | large_string |
| battery_pct | int64 |

The spec mentions duplicate GPS retries. Need to check whether
these share the same `ping_id` and whether the payload changes
between retries.

### Ingestion notes

Both datasets are already in Parquet, so we can preserve the
original files in the raw bucket without re-serialising them.

Some October files have a last modified date of 25 November.
This could be a historical upload. Either way, using the latest
partition date as a watermark would miss files added to older
partitions.

Given the current volume, we'll list both prefixes on each run
and compare object metadata against the file registry before
transferring anything.

All columns are nullable in the Parquet schema, including the
expected keys. Actual null rates and uniqueness still need checking.

### Profiling

```bash
uv run --no-project --with boto3 --with pyarrow scripts/profile_s3.py
```

Requires the `cde-provider` AWS profile.

## PostgreSQL

Tables listed in the source spec. Still to be verified against
Supabase.

| Table | Primary key | Candidate watermark |
|---|---|---|
| users | user_id | updated_at |
| restaurants | restaurant_id | updated_at |
| orders | order_id | updated_at |
| order_items | order_item_id | created_at |
| payments | payment_id | updated_at |
| couriers | courier_id | created_at |

`order_items` and `couriers` don't have an `updated_at` column.
Need to confirm whether existing records can change before
deciding how to load them incrementally.


### Data quality findings

#### App events

All 77,490 events have unique, populated event IDs.
All values in `event_properties` are valid JSON.

`order_id` is only populated for `order_placed` events.
There are 15,500 distinct order IDs across 15,500 order
placement events.

| Event | Records |
|---|---:|
| app_opened | 15,495 |
| restaurant_viewed | 15,498 |
| item_added | 15,498 |
| checkout_started | 15,499 |
| order_placed | 15,500 |

Of the 15,500 sessions, 15,495 contain all five event types.
Five sessions have an order without an app opening event,
and one has an order without a checkout event.

Every session contains an order placement. Confirm whether
the source export includes non-converting sessions before
using it for conversion or abandonment reporting.

#### Driver GPS pings

80,073 records contain 79,241 distinct ping IDs.

832 ping IDs occur twice with identical payloads and different
receipt timestamps. These appear to be transmission retries.
No conflicting payloads were found.

Retain the earliest received observation per ping ID in Silver.
Preserve all source records in Bronze.

11 records have a heading of 360 degrees. Normalise these
to 0 degrees in Silver.

No invalid coordinate ranges, negative speeds or out-of-range
battery percentages were found.

The only observed courier statuses are `delivering` and
`delivered`. GPS data alone cannot establish idle time
or shift availability.

#### Source latency

| Metric | App events | GPS pings |
|---|---:|---:|
| Average | 15.52s | 4.59s |
| Median | 16s | 5s |
| P95 | 29s | 8s |
| Maximum | 30s | 12s |

No negative receipt latencies were observed.

These figures measure the time between event creation and
source receipt. S3 file arrival latency is measured separately.