from datetime import timedelta

import pendulum
from airflow.providers.amazon.aws.hooks.s3 import S3Hook
from airflow.sdk import dag, task

from cdebite.s3_ingestion import ingest_dataset


@task(retries=2, retry_delay=timedelta(minutes=1))
def ingest(dataset: str):
    source = S3Hook(aws_conn_id="aws_source")
    destination = S3Hook(aws_conn_id="aws_destination")

    return ingest_dataset(source.get_conn(), destination.get_conn(), dataset)


@dag(
    schedule=None,
    start_date=pendulum.datetime(2026, 1, 1, tz="UTC"),
    catchup=False,
    max_active_runs=1,
)
def ingest_s3():
    for dataset in ("app_events", "driver_gps_pings"):
        ingest.override(task_id=f"ingest_{dataset}")(dataset)


ingest_s3()