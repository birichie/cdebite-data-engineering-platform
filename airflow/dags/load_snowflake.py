from datetime import timedelta

import pendulum
from airflow.providers.amazon.aws.hooks.s3 import S3Hook
from airflow.providers.snowflake.hooks.snowflake import SnowflakeHook
from airflow.sdk import dag, task

from cdebite.google_sheets_ingestion import SHEETS
from cdebite.postgres_ingestion import TABLES
from cdebite.snowflake_loading import load_dataset


DATASETS = {
    "postgres": TABLES,
    "google_sheets": SHEETS,
    "s3": ("app_events", "driver_gps_pings"),
}


@task(retries=2, retry_delay=timedelta(minutes=2))
def load(source: str, dataset: str):
    s3 = S3Hook(aws_conn_id="aws_destination").get_conn()
    snowflake = SnowflakeHook(snowflake_conn_id="snowflake_default")

    with snowflake.get_conn() as conn:
        return load_dataset(s3, conn, source, dataset)


@dag(
    schedule=None,
    start_date=pendulum.datetime(2026, 12, 23, tz="UTC"),
    catchup=False,
    max_active_runs=1,
    max_active_tasks=2,
)
def load_snowflake():
    for source, datasets in DATASETS.items():
        for dataset in datasets:
            load.override(task_id=f"load_{dataset}")(source, dataset)


load_snowflake()