# CDEBite

CDEBite brings together orders, payments, app activity and delivery data for
a food delivery business in Portugal. Two Snowflake tables answer the main
reporting questions.

| Question | Table | One row per |
| --- | --- | --- |
| How many orders were delivered or cancelled, and how long did delivery take? | `GOLD.MART_DAILY_ORDERS` | Order date |
| How often does each customer order, and what is their delivered order value? | `GOLD.MART_CUSTOMER_ORDERS` | Customer, including those with no orders |

Delivered order value sums the order totals for delivered orders. It excludes
adjustments for refunds, restaurant commissions and courier costs.

## Daily pipeline

Airflow runs `cdebite_pipeline` at midnight UTC. It extracts 12 datasets,
loads them into Snowflake through an internal stage and runs `dbt build`.

```mermaid
flowchart LR
    P[PostgreSQL] --> R[S3 raw bucket]
    S[Google Sheets] --> R
    E[S3 events and GPS] --> R
    R --> L[Snowflake Landing]
    L --> B[Bronze]
    B --> V[Silver]
    V --> G[Gold]
```

Orders, payments, users and restaurants use an update timestamp with a one-day
overlap. Couriers, order items and Google Sheets use snapshots. The S3 extractor
compares file ETags to pick up changes in older partitions.

The overlap can miss older corrections and hard deletes. The
[operations guide](docs/operations.md) explains how to check for differences.

## Data quality

The first GPS extract contained 80,073 rows. I checked the 832 repeated ping
IDs and found no conflicting observations. Bronze preserves the source rows.
Silver keeps one observation per ping.

Initially, 220 support tickets had no matching order. Silver strips a leading
hash sign and standardises case. All 662 tickets then matched orders.

See the [source inventory](docs/source_inventory.md), [dbt models](dbt/cdebite/README.md)
and [Snowflake checks](scripts/sql/check_data.sql).

## Deployment

Terraform provisions the infrastructure. After the schemas and roles exist,
run [grants.sql](infra/snowflake/grants.sql) in Snowflake as SECURITYADMIN.
It gives dbt read access to Landing and analysts read access to Gold.

```mermaid
flowchart LR
    M[Merge to main] --> A[GitHub Actions]
    A -->|Publish image| E[Amazon ECR]
    A -->|Send command| S[Systems Manager]
    S -->|Start deployment| H[EC2]
    E -->|Pull image| H
    H --> C[Docker Compose]
```

The [workflow](.github/workflows/publish-airflow.yml) runs for application
changes on main. Docker Compose runs Airflow and its PostgreSQL metadata
database on one EC2 instance. Terraform changes are applied separately.
