# CDEBite

A daily pipeline for a food delivery business in Portugal. It combines orders
and payments from PostgreSQL, app events and GPS data from S3, and operational
records from Google Sheets.

## What the reports show

- `mart_daily_orders` tracks order volume, cancellations, promo usage, delivered
  order value and average delivery time by order date.
- `mart_customer_orders` shows order history and delivered order value per
  customer, including customers who have never ordered.

Delivered order value sums the total amount on delivered orders. It does not
account for refunds, restaurant commissions or courier costs.

## How it runs

Airflow runs `cdebite_pipeline` at midnight UTC. It collects 12 datasets in S3,
loads Parquet files into Snowflake through an internal stage and runs `dbt build`.
The [dbt project](dbt/cdebite/README.md) describes the models and tests.

Orders, payments, users and restaurants use an update timestamp with a one-day
overlap. Couriers, order items and Google Sheets use snapshots. S3 files are
checked for changes using their ETags.

The timestamp window can miss older corrections and hard deletes. The
[operations guide](docs/operations.md) explains how to check for differences.

## Deployment

Docker Compose runs Airflow and its PostgreSQL metadata database on one EC2
instance. Terraform manages the AWS and Snowflake resources in
`infra/terraform/environments/dev`. The GitHub Actions workflow publishes
a commit-tagged image to ECR and uses Systems Manager to deploy it to EC2.

See the [source inventory](docs/source_inventory.md) for the original findings.
Run [these SQL checks](scripts/sql/check_data.sql) in Snowflake after a dbt build
to review GPS duplicates, refund references and order totals.
