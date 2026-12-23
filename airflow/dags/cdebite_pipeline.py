from datetime import timedelta, timezone

import pendulum
from airflow.providers.amazon.aws.hooks.s3 import S3Hook
from airflow.providers.snowflake.hooks.snowflake import SnowflakeHook
from airflow.providers.standard.operators.bash import BashOperator
from airflow.sdk import CronDataIntervalTimetable, TaskGroup, dag, get_current_context, task

from cdebite.google_sheets_ingestion import SHEETS, ingest_sheet
from cdebite.postgres_ingestion import INITIAL_CUTOFF, TABLES, ingest_table
from cdebite.s3_ingestion import ingest_dataset
from cdebite.snowflake_loading import load_dataset


DATASETS = {
    "postgres": TABLES,
    "google_sheets": SHEETS,
    "s3": ("app_events", "driver_gps_pings"),
}


@task
def extract_postgres(table: str):
    context = get_current_context()
    start = context.get("data_interval_start")
    end = context.get("data_interval_end")

    # Manual runs without a logical date use the last complete UTC day.
    if start is None or end is None:
        end = pendulum.instance(context["dag_run"].start_date).in_timezone("UTC").start_of("day")
        start = end.subtract(days=1)

    s3 = S3Hook(aws_conn_id="aws_destination").get_conn()
    return ingest_table(s3, table, start, end)


@task
def extract_google_sheets(dataset: str):
    context = get_current_context()
    extract_date = context["dag_run"].start_date.astimezone(timezone.utc).date()
    s3 = S3Hook(aws_conn_id="aws_destination").get_conn()
    return ingest_sheet(s3, dataset, extract_date)


@task
def extract_s3(dataset: str):
    source = S3Hook(aws_conn_id="aws_source").get_conn()
    destination = S3Hook(aws_conn_id="aws_destination").get_conn()
    return ingest_dataset(source, destination, dataset)


@task
def load(source: str, dataset: str):
    s3 = S3Hook(aws_conn_id="aws_destination").get_conn()
    snowflake = SnowflakeHook(snowflake_conn_id="snowflake_default")
    with snowflake.get_conn() as conn:
        return load_dataset(s3, conn, source, dataset)


@dag(
    schedule=CronDataIntervalTimetable("0 0 * * *", timezone="UTC"),
    start_date=INITIAL_CUTOFF - timedelta(days=1),
    catchup=True,
    max_active_runs=1,
    max_active_tasks=2,
    default_args={"retries": 2, "retry_delay": timedelta(minutes=2)},
    tags=["cdebite"],
)
def cdebite_pipeline():
    with TaskGroup("extract") as extract:
        for table in TABLES:
            extract_postgres.override(task_id=f"postgres_{table}")(table)

        for dataset in SHEETS:
            extract_google_sheets.override(task_id=f"sheets_{dataset}")(dataset)

        for dataset in DATASETS["s3"]:
            extract_s3.override(task_id=f"s3_{dataset}")(dataset)

    with TaskGroup("load") as landing:
        for source, datasets in DATASETS.items():
            for dataset in datasets:
                load.override(task_id=f"{source}_{dataset}")(source, dataset)

    transform = BashOperator(
        task_id="dbt_build",
        bash_command=(
            'set -e; '
            'export DBT_ENV_SECRET_KEY_PASSPHRASE="$(cat /run/secrets/dbt_passphrase)"; '
            'exec "$DBT_VENV/bin/dbt" build'
        ),
        do_xcom_push=False,
        skip_on_exit_code=None,
    )

    extract >> landing >> transform


cdebite_pipeline()
