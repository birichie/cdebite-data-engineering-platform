# CDEBite dbt models

Airflow loads 12 Snowflake tables in LANDING. Each row contains the source
record, file name, load time and an optional file ETag.

| Schema | Models | Purpose |
| --- | --- | --- |
| BRONZE | 12 tables | Extract typed columns and retain source metadata. |
| SILVER | 12 views | Clean records, resolve duplicate IDs and select the latest snapshots. |
| GOLD | 6 dimensions, 7 facts and 2 marts | Model business events and report daily and customer order totals. |

The tables rebuild on each run. The current data fits a full rebuild, so only
the ingestion step tracks changed files and update timestamps.

## Run locally

Run from the repository root with the local scheduler running and credentials configured.

```bash
docker compose exec airflow-scheduler bash -c '
    export DBT_ENV_SECRET_KEY_PASSPHRASE="$(cat /run/secrets/dbt_passphrase)"
    "$DBT_VENV/bin/dbt" build
'
```

To work on a single model, append `--select silver_orders` to the dbt command
once its upstream models exist.

## Checks

Bronze row counts must match Landing. Silver checks account for repeated IDs
and daily snapshots. Gold fact counts must match their Silver inputs.

For example, the initial GPS extract had 80,073 rows and 79,241 distinct ping
IDs. Bronze keeps all observations. Silver keeps one record per ping and
converts a heading of 360 degrees to zero.
