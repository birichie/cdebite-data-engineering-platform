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

Copy the original Parquet files into the raw bucket.
Check object metadata against the file registry on each run
to identify new or modified files, including files added to
older partitions.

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

Use `updated_at` with an overlap window for incremental
extracts. Hard deletes require separate reconciliation.

Extract couriers and order_items in full. Neither table
has an updated_at column, and both are small enough to
reload on each run.


### Findings

- Orders, order items and payments cover October 2026.
  Order updates extend into November.
- Order line totals reconcile with order subtotals across
  all 15,500 orders.
- Payments are recorded at the attempt level. 1,827 orders
  have two payment attempts.
- All non-cancelled orders have one successful payment.
  Cancelled orders have failed payments only.
- Payment amounts match order totals. All payments are in EUR.
- 30 user accounts are marked as deleted and 83 are suspended.
  These records remain in the source.
- 11 restaurants are inactive.
- No orphaned user, restaurant or courier references were
  found in orders.
- Users and couriers contain personal information. Access to
  these fields should be restricted downstream.

## Google Sheets

Pending source discovery.