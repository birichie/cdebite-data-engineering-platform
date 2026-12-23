# CDEBite dbt project

This project transforms data from the Snowflake LANDING schema
into analytical models using dbt Core.

## Model structure

| Layer | Purpose | Default materialisation |
|---|---|---|
| Bronze | Extract and type source fields while preserving ingestion metadata | Table |
| Silver | Clean, deduplicate and standardise records | View |
| Gold | Build dimensional models and business metrics | Table |

## Sources

The project reads 12 landing tables from three sources.

- PostgreSQL — six transactional and operational tables.
- Amazon S3 — application events and courier GPS data.
- Google Sheets — four commercial and operational datasets.

Source definitions are maintained in `models/sources.yml`.

## Running dbt

Run commands from the repository root with the Airflow scheduler running.

Build and test the Bronze models.

```bash
docker compose exec airflow-scheduler bash -c '
    export DBT_ENV_SECRET_KEY_PASSPHRASE="$(cat /run/secrets/dbt_passphrase)"
    "$DBT_VENV/bin/dbt" build --select path:models/bronze
'
```

## Data quality

Bronze models check that record identifiers and required ingestion
metadata are populated. A reconciliation test compares each Bronze
table's row count against its corresponding Landing table.

Repeated source records are preserved for downstream processing.

## Configuration

The project uses the `cdebite` profile and authenticates to Snowflake
using the `SVC_DBT` service user with the `CDEBITE_TRANSFORMER` role.