# CDEBite Data Engineering Platform

[View the CDEBite project presentation (PDF)](docs/CDEBite.pdf)

CDEBite is a food delivery company operating in Portugal. Orders and payments
live in PostgreSQL, support teams track refunds in Google Sheets, and the app
writes events and courier GPS readings to Amazon S3.

This daily batch pipeline brings 12 datasets into Snowflake so analysts can
trace an order from placement through delivery, payment retries and refunds.

## Architecture

![CDEBite data flow from PostgreSQL, Google Sheets and S3 through Airflow on EC2 to Snowflake](docs/cdebite-platform.svg)

[Airflow](airflow/dags/cdebite_pipeline.py) starts a batch at midnight UTC.

1. Python extractors write Parquet files to CDEBite’s raw S3 bucket, separate
   from the provider’s bucket.
2. Once all 12 extracts succeed, the loader reads new or changed files from S3,
   uploads them to Snowflake’s internal `@RAW_STAGE` with `PUT` and runs
   `COPY INTO` to populate Landing.
3. After all 12 loads succeed, Airflow runs `dbt build`. dbt Core runs in the
   Airflow image on EC2. Snowflake executes the SQL.

## Tech stack

| Component | Technology |
| --- | --- |
| Ingestion and orchestration | Python, Apache Airflow |
| Raw storage | Amazon S3, Parquet |
| Warehousing and transformation | Snowflake, dbt Core |
| Runtime | Amazon EC2, Docker Compose |
| Infrastructure | Terraform |
| Deployment | GitHub Actions, Amazon ECR, AWS Systems Manager |

## Project structure

```text
.github/workflows/          Build and deploy the Airflow image
airflow/dags/               Pipeline definition, extractors and Snowflake loader
config/                     dbt profile and Google federation configuration
dbt/cdebite/                SQL models, macros and data tests
docker/                     Airflow image and PostgreSQL initialisation
docs/                       Source inventory and operating instructions
infra/snowflake/            Snowflake grants
infra/terraform/            State bootstrap and development infrastructure
scripts/                    Deployment, reconciliation and SQL checks
compose.yaml                Local services
compose.ec2.yaml            EC2 overrides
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

## Data modelling

The [dbt project](dbt/cdebite/README.md) contains 12 Bronze tables, 12 Silver
views and 15 Gold tables. Bronze extracts typed columns and keeps the source
metadata. Silver resolves duplicates and standardises identifiers. Gold contains
six dimensions, seven fact tables and two order summaries. The
`CDEBITE_ANALYST` role has read-only access to current and future Gold tables.

### Why orders and payments are separate

The October extract contained 15,500 orders and 17,327 payment attempts.
A second attempt on 1,827 orders accounted for the difference.

[`fct_orders`](dbt/cdebite/models/gold/facts/fct_orders.sql) keeps one row per
order. [`fct_payments`](dbt/cdebite/models/gold/facts/fct_payments.sql) keeps
every attempt, but only successful attempts contribute to `paid_amount`.
When joining payments and items, aggregate each by order first. Otherwise,
an order with three items and two payment attempts produces six rows.

## Data quality

- **GPS readings.** The initial extract contained 80,073 rows. I checked the
  repeated ping IDs and found 832 extra rows with identical readings. Silver
  keeps one row per `ping_id`, leaving 79,241 observations.
- **Support tickets.** Initially, 220 of 662 tickets failed to match an order.
  All 220 unmatched IDs were 37 characters long instead of 36. Removing a
  leading `#` and standardising case brought the unmatched count to zero.

The [SQL checks](scripts/sql/check_data.sql) cover duplicate pings, unmatched
tickets and differences between order subtotals and line items.

## Engineering decisions and trade-offs

**Why keep both S3 and Landing?** S3 lets me replay an extract without going
back to the source. Landing keeps each record as a Snowflake `VARIANT` alongside
the file name, load time and optional ETag. I can inspect the original values
in SQL before casting them. The trade-off is an extra load step and a second
copy of the data.

**Incremental extraction, full dbt builds.** Reading only recent changes reduces
the load on PostgreSQL. At the current volume, rebuilding the dbt tables keeps
corrections simple. Warehouse work grows with the full history.

**Late updates and missed runs.** The one-day overlap can miss older changes
and hard deletes. I use a [reconciliation check](docs/operations.md#source-reconciliation)
to identify differences. Airflow catches up missed intervals, but the Sheets
extractor can only read the current values. It cannot recreate a missed snapshot.

**One EC2 instance.** I reduced the host from 8 GiB to 4 GiB after checking
memory use. A manual rerun took 62 seconds on the smaller instance. Airflow and
its PostgreSQL metadata database share that host, so an outage stops scheduling.
Back up the metadata database before replacing the instance.

**Network access.** A public IPv4 address lets EC2 reach external services
without a NAT gateway. The address has an hourly cost. The security group
allows all outbound IPv4 traffic and has no inbound rules. Airflow listens on
loopback and I use Session Manager for access.

## Getting started

You need Git, Python 3, Terraform, the AWS CLI and GitHub CLI, plus access to
AWS, Snowflake, Google Cloud and the source datasets.

```bash
git clone git@github.com:birichie/cdebite-data-engineering-platform.git
cd cdebite-data-engineering-platform
```

The configuration references the original AWS accounts, subnet and Snowflake
environment. Review those settings before provisioning resources.

Follow the [first deployment guide](docs/operations.md#first-deployment) to
configure AWS profiles, Terraform state and Snowflake keys, provision the
infrastructure, grant access to the sheets and populate Parameter Store.
Then [set the instance ID and deploy](docs/operations.md#deploy). Keep the
local scheduler paused while the EC2 scheduler is active.

## Running the pipeline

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

## Deployment

[GitHub Actions](.github/workflows/publish-airflow.yml) uses OIDC to assume an
AWS role. Changes to application or deployment files on `main` trigger the
workflow. It publishes the Airflow image to ECR using the commit SHA as the
tag and starts the deployment through Systems Manager.

EC2 uses its instance role to pull the image and read secrets from Parameter
Store. The [deployment script](scripts/deploy-ec2.sh) starts the Compose services
and checks Airflow health, DAG imports and pipeline registration.

Apply Terraform changes separately, including changes to
[`pull-release.sh`](scripts/pull-release.sh), which is embedded in the Systems
Manager document.

## Documentation

- [Source inventory and profiling findings](docs/source_inventory.md)
- [dbt models and local builds](dbt/cdebite/README.md)
- [Deployment, reconciliation and recovery](docs/operations.md)
