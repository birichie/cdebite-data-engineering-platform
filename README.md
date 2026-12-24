# CDEBite data pipeline

CDEBite is a food delivery business in Portugal. Orders and payments come from
PostgreSQL, support teams track refunds in Google Sheets, and the app writes
events and courier GPS readings to S3.

This project brings 12 datasets into Snowflake so an analyst can trace an order
from placement through payment, delivery and any subsequent refund request.

## Architecture

[Airflow](airflow/dags/cdebite_pipeline.py) schedules one batch at midnight UTC.
All 12 extracts must finish before loading starts. Once all 12 loads succeed,
Airflow runs `dbt build` to transform and test the data.

```mermaid
flowchart LR
    P[PostgreSQL] --> R[Raw Parquet in S3]
    G[Google Sheets] --> R
    S[S3 events and GPS] --> R
    R -->|Airflow| L[Snowflake Landing]
    L -->|dbt| B[Bronze]
    B --> V[Silver]
    V --> D[Gold]
```

## Data ingestion

The [extractors](airflow/dags/cdebite) use the change information available
from each source.

| Source | Datasets | How changes are detected |
| --- | --- | --- |
| PostgreSQL | Orders, payments, users, restaurants | Read rows by `updated_at` with a one-day overlap. |
| PostgreSQL | Couriers, order items | Take a full snapshot because neither table has an update timestamp. |
| Google Sheets | Courier shifts, campaigns, restaurant contracts, support tickets | Keep the first successful snapshot of each sheet per UTC run date. |
| Amazon S3 | App events, driver GPS pings | Compare source ETags with the metadata on the raw copies, including older partitions. |

The [Snowflake loader](airflow/dags/cdebite/snowflake_loading.py) skips files
whose path and ETag already match Landing. To replace a changed file, it deletes
the previous rows and loads the replacement in one transaction. If the load
fails, Snowflake rolls back that file's changes. Earlier files stay committed.

## Data modelling and quality

The [dbt project](dbt/cdebite/README.md) contains 12 Bronze tables, 12 Silver
views and 15 Gold tables. Bronze extracts typed columns and keeps the source
metadata. Silver resolves duplicates and standardises identifiers. Gold contains
six dimensions, seven fact tables and two order summaries.

### Why orders and payments are separate

The October extract contained 15,500 orders and 17,327 payment attempts.
A second attempt on 1,827 orders accounted for the difference.

[`fct_orders`](dbt/cdebite/models/gold/facts/fct_orders.sql) keeps one row per
order. [`fct_payments`](dbt/cdebite/models/gold/facts/fct_payments.sql) keeps
every attempt, but only successful attempts contribute to `paid_amount`.
When joining payments and items, aggregate each by order first. Otherwise,
an order with three items and two payment attempts produces six rows.

### What changed between Bronze and Silver

- **GPS readings.** The initial extract contained 80,073 rows. I checked the
  repeated ping IDs and found 832 extra rows with identical readings. Silver
  keeps one row per `ping_id`, leaving 79,241 observations.
- **Support tickets.** Initially, 220 of 662 tickets failed to match an order.
  All 220 unmatched IDs were 37 characters long instead of 36. Removing a
  leading `#` and standardising case brought the unmatched count to zero.

The [SQL checks](scripts/sql/check_data.sql) cover duplicate pings, unmatched
tickets and differences between order subtotals and line items.

## Engineering decisions and trade-offs

**Why keep both S3 and Landing?** S3 lets me reload an extract without going
back to the provider. Landing stores each record as a Snowflake `VARIANT`
alongside its file name, load time and ETag when available. That gives me a
place to check the original values in SQL before dbt casts them. The cost is
an extra load step and a second copy of the data.

**Incremental extracts, full dbt builds.** Reading only recent PostgreSQL
changes reduces the work on the source database. At the current volume,
rebuilding the dbt tables keeps corrections straightforward and avoids a
separate merge rule for each model. Warehouse work grows with the full history,
even when only a few orders change.

**Late corrections and missed runs.** The one-day overlap gives delayed updates
a second chance to arrive. Older changes and hard deletes can still be missed.
The [reconciliation check](docs/operations.md#source-reconciliation) helps
identify differences. Airflow catches up missed intervals on restart, but
Google Sheets only exposes the current values to this extractor. A catch-up
run cannot reconstruct yesterday's sheet.

**One EC2 instance.** Airflow and its PostgreSQL metadata database share a
single Docker Compose host. I reduced the instance from 8 GiB to 4 GiB after
checking memory use. A manual rerun finished in 62 seconds on the smaller host.
This keeps the deployment small, but an outage stops scheduling and the
metadata database needs a backup before replacing the host.

**Network access.** EC2 uses a public IPv4 address to reach external services
without a NAT gateway. The security group has no inbound rules. Airflow listens
on the host's loopback interface and I use Session Manager for access.
The public address has an hourly cost and the security group allows outbound
IPv4 traffic on all ports.

## Running and deploying the project

For a first deployment, follow the [setup and operations guide](docs/operations.md).
The configuration assumes access to the original AWS and Snowflake accounts,
the source bucket, Supabase and the four spreadsheets.

On a running EC2 host, use Session Manager to check the latest runs. If the
pipeline is idle and you need a fresh run, use the second command.

```bash
sudo docker exec cdebite-airflow-scheduler-1 airflow dags list-runs cdebite_pipeline --limit 3
sudo docker exec cdebite-airflow-scheduler-1 airflow dags trigger cdebite_pipeline
```

A manual run without a logical date uses the last complete UTC day for
PostgreSQL. To check the payment retries after a build, run this in Snowflake.

```sql
select
    count(*) as orders_with_payments,
    count_if(attempts > 1) as orders_with_retries
from (
    select order_id, count(*) as attempts
    from cdebite_dev.gold.fct_payments
    group by order_id
) as payments_per_order;
```

[GitHub Actions](.github/workflows/publish-airflow.yml) publishes application
changes on `main` to ECR using the commit SHA as the image tag. Systems Manager
runs the deployment on EC2. [Terraform changes](infra/terraform/environments/dev)
are applied separately.

See the [source inventory](docs/source_inventory.md) for dataset coverage,
column counts and profiling findings.
