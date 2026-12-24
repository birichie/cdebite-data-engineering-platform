# Source inventory

## AWS S3

- Bucket: `s3://cde-capstone-project/cdebite/`
- Region: `eu-central-1`
- Format: Parquet (Snappy)
- Partitioning: `year=YYYY/month=MM/day=DD`
- Coverage: October 2026

| Dataset | Files | Rows | Columns | Size |
|---|---:|---:|---:|---:|
| app_events | 31 | 77,490 | 13 | 6.42 MiB |
| driver_gps_pings | 31 | 80,073 | 12 | 7.13 MiB |

### Ingestion

Each run checks all source partitions. The extractor stores the source ETag
in the raw object's `source-etag` metadata. It skips unchanged files and
copies new or changed files, including those in older partitions.

### Findings

- Both datasets have consistent schemas across all 31 files.
- All event IDs are unique.
- `event_properties` contains valid JSON stored as a string.
- Every recorded session contains an order placement. The
  extract cannot be used to measure abandonment reliably.
- GPS data contains 832 additional records with repeated ping IDs.
- 11 GPS records have a heading of 360 degrees.
- Courier statuses are limited to `delivering` and `delivered`.
  Idle time cannot be determined from this dataset alone.

## PostgreSQL

- Provider: Supabase
- Database: `postgres`
- Schema: `cde_capstone_project`

| Table | Rows | Extraction | Watermark |
|---|---:|---|---|
| users | 2,000 | Incremental | updated_at |
| restaurants | 120 | Incremental | updated_at |
| couriers | 150 | Full snapshot | — |
| orders | 15,500 | Incremental | updated_at |
| order_items | 38,754 | Full snapshot | — |
| payments | 17,327 | Incremental | updated_at |

### Ingestion

The initial load covers rows with `updated_at` before 22 December 2026
at 00:00 UTC. Daily loads include the preceding 24 hours as a provisional
allowance for late updates. Longer delays can still cause missed changes.
Deduplicate overlapping batches downstream by primary key and update time.
Hard deletes require separate reconciliation.

Couriers and order items have no `updated_at` column. Each run captures
their current state. The `extract_date` partition identifies the scheduled
interval, not the time the snapshot was taken.

Retries skip existing keys. Empty incremental windows produce no file
and are queried again on retry. Empty snapshots still produce a file, which the Snowflake loader rejects.

### Findings

- Orders, order items and payments cover October 2026.
  Order updates extend into November.
- Order line totals reconcile with order subtotals across
  all 15,500 orders.
- Payments are recorded at the attempt level. 1,827 orders
  have two payment attempts.
- The snapshot shows 14,402 successful payments. Validate success counts per
  order before reporting them. Aggregate items and payments separately to
  avoid multiplying line items by retries. Successful payments include 2,000
  orders still in progress. Report delivered sales separately.
- Payment amounts match order totals. All payments are in EUR.
- 30 user accounts are marked as deleted and 83 are suspended.
  These records remain in the source.
- 11 restaurants are inactive.
- No orphaned user, restaurant or courier references were
  found in orders.
- Users and couriers contain personal information. Access to
  these fields should be restricted downstream.

## Google Sheets

Four spreadsheets maintained in Google Drive. Each contains
a single worksheet named `Sheet1`.

| Dataset | Rows | Columns | Key |
|---|---:|---:|---|
| courier_shifts_incentives | 3,472 | 8 | shift_id |
| marketing_campaigns_promos | 5 | 9 | campaign_promo_id |
| restaurant_commission_contracts | 240 | 7 | contract_id |
| support_refunds_disputes | 662 | 6 | ticket_id |

### Ingestion

The extractor reads all four spreadsheets because they lack reliable update
timestamps. S3 keeps the first successful upload for each sheet per UTC run
date. A same-day retry leaves that file unchanged. Backfills read the current
sheet and cannot reconstruct earlier versions.

Dates and timestamps are returned as Google Sheets serial
numbers when reading unformatted values. Record the spreadsheet time zone
before interpreting timestamp values. Preserve the original serials in raw.

### Findings

- All four datasets have unique, populated primary identifiers.
- No overlapping shifts were found across the 150 couriers.
- Promo codes use mixed capitalisation. Discounts can be
  percentage-based or fixed amounts.
- Each restaurant has two consecutive commission contracts.
  Commission rates range from 12.5% to 28%.
- Orders must be matched to the contract effective on the
  order date.
- Of the 662 support tickets, 336 are approved and 326
  are pending. Each references a distinct order.
