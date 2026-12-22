# CDEBite Data Platform

CDEBite is a food delivery platform operating across Lisbon, Porto, Braga and Coimbra. Its transactional, application and operational data are distributed across PostgreSQL, Amazon S3 and Google Sheets.

This project brings these sources together to support analysis of order profitability, delivery performance, customer retention and marketing effectiveness.

## Architecture

The planned architecture uses Apache Airflow to orchestrate ingestion into Amazon S3, Snowflake for analytical storage and dbt Core for transformations and dimensional modelling. AWS infrastructure is provisioned with Terraform.

## Data sources

- **PostgreSQL** — orders, order items, payments, customers, restaurants and couriers.
- **Amazon S3** — application events and courier GPS data stored as partitioned Parquet files.
- **Google Sheets** — courier shifts, marketing campaigns, restaurant commission contracts and customer refunds.

The [source inventory](docs/source_inventory.md) documents the schemas, data volumes, quality checks and ingestion considerations for each source.

## Local development

The local environment runs Airflow 3.4.1 with LocalExecutor and PostgreSQL 16 using Docker Compose.

Build the Airflow image from the repository root.

```bash
docker build -t cdebite-airflow:dev docker/airflow
```

Credentials are managed through AWS Systems Manager Parameter Store and supplied to containers using Docker Compose secrets.

See the [local development guide](docs/local_development.md) for setup and authentication instructions.

## Infrastructure

Terraform configurations are maintained under `infra/terraform/`.

- `bootstrap/` provisions the S3 backend for Terraform state.
- `environments/dev/` manages development infrastructure.