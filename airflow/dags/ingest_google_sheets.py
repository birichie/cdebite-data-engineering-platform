from datetime import timedelta, timezone

import pendulum
from airflow.providers.amazon.aws.hooks.s3 import S3Hook
from airflow.sdk import dag, get_current_context, task

from cdebite.google_sheets_ingestion import SHEETS, ingest_sheet


@task(retries=2, retry_delay=timedelta(minutes=2))
def ingest(dataset: str):
    context = get_current_context()
    extract_date = context["dag_run"].start_date.astimezone(timezone.utc).date()

    s3 = S3Hook(aws_conn_id="aws_destination").get_conn()

    return ingest_sheet(s3, dataset, extract_date)


@dag(
    schedule="0 0 * * *",
    start_date=pendulum.datetime(2026, 12, 22, tz="UTC"),
    catchup=False,
    max_active_runs=1,
    max_active_tasks=2,
)
def ingest_google_sheets():
    for dataset in SHEETS:
        ingest.override(task_id=f"ingest_{dataset}")(dataset)


ingest_google_sheets()
