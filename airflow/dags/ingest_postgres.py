from datetime import timedelta

from airflow.providers.amazon.aws.hooks.s3 import S3Hook
from airflow.sdk import CronDataIntervalTimetable, dag, get_current_context, task

from cdebite.postgres_ingestion import INITIAL_CUTOFF, TABLES, ingest_table


@task(retries=2, retry_delay=timedelta(minutes=2))
def ingest(table: str):
    context = get_current_context()
    s3 = S3Hook(aws_conn_id="aws_destination").get_conn()

    return ingest_table(
        s3, table, context["data_interval_start"], context["data_interval_end"]
    )


@dag(
    schedule=CronDataIntervalTimetable("0 0 * * *", timezone="UTC"),
    start_date=INITIAL_CUTOFF - timedelta(days=1),
    catchup=True,
    max_active_runs=1,
    max_active_tasks=2,
)
def ingest_postgres():
    for table in TABLES:
        ingest.override(task_id=f"ingest_{table}")(table)


ingest_postgres()