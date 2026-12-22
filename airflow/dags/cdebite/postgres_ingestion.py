import json
from datetime import datetime, timedelta

import pendulum
import psycopg
import pyarrow as pa
import pyarrow.parquet as pq
from airflow.providers.amazon.aws.hooks.ssm import SsmHook
from botocore.exceptions import ClientError
from psycopg import sql
from psycopg.rows import dict_row

from cdebite.config import RAW_BUCKET


SCHEMA = "cde_capstone_project"
SSM_PARAMETER = "/production/supabase/database/credentials"

INITIAL_CUTOFF = pendulum.datetime(2026, 12, 22, tz="UTC")
LOOKBACK = timedelta(days=1)

TABLES = {
    "users": "updated_at",
    "restaurants": "updated_at",
    "couriers": None,
    "orders": "updated_at",
    "order_items": None,
    "payments": "updated_at",
}

ARROW_TYPES = {
    "uuid": pa.string(),
    "varchar": pa.string(),
    "text": pa.string(),
    "bpchar": pa.string(),
    "int4": pa.int32(),
    "bool": pa.bool_(),
    "timestamptz": pa.timestamp("us", tz="UTC"),
}


def get_postgres_connection():
    ssm = SsmHook(aws_conn_id="aws_source")
    credentials = json.loads(ssm.get_parameter_value(SSM_PARAMETER))

    conn = psycopg.connect(
        host=credentials["host"],
        port=5432,
        dbname=credentials["database_name"],
        user=credentials["username"],
        password=credentials["password"],
        sslmode="verify-full",
        sslrootcert="/etc/ssl/supabase-ca.crt",
        connect_timeout=15,
        application_name="cdebite_ingestion",
        row_factory=dict_row,
    )

    conn.read_only = True

    return conn


def extract_table(
    conn,
    table: str,
    start: datetime | None = None,
    end: datetime | None = None,
):
    watermark = TABLES[table]

    query = sql.SQL("SELECT * FROM {}.{}").format(
        sql.Identifier(SCHEMA),
        sql.Identifier(table),
    )

    params = {}

    if watermark:
        if end is None:
            raise ValueError(f"An end time is required for {table}")

        column = sql.Identifier(watermark)

        query += sql.SQL(" WHERE {} < %(end)s").format(column)
        params["end"] = end

        if start is not None:
            if start >= end:
                raise ValueError("Start time must be before end time")

            query += sql.SQL(" AND {} >= %(start)s").format(column)
            params["start"] = start

    with conn.cursor() as cur:
        cur.execute(query, params)
        return cur.fetchall(), cur.description


def to_arrow_table(rows, columns) -> pa.Table:
    fields = []
    uuid_columns = []

    for column in columns:
        pg_type = psycopg.adapters.types[column.type_code].name

        if pg_type == "numeric":
            arrow_type = pa.decimal128(column.precision, column.scale)
        else:
            arrow_type = ARROW_TYPES[pg_type]

        if pg_type == "uuid":
            uuid_columns.append(column.name)

        fields.append(pa.field(column.name, arrow_type))

    for row in rows:
        for name in uuid_columns:
            if row[name] is not None:
                row[name] = str(row[name])

    return pa.Table.from_pylist(rows, schema=pa.schema(fields))


def to_parquet(table: pa.Table) -> bytes:
    buffer = pa.BufferOutputStream()

    pq.write_table(table, buffer, compression="snappy")

    return buffer.getvalue().to_pybytes()


def upload_parquet(s3, bucket: str, key: str, data: bytes) -> str:
    try:
        s3.put_object(
            Bucket=bucket,
            Key=key,
            Body=data,
            ContentType="application/octet-stream",
            IfNoneMatch="*",
        )

    except ClientError as error:
        if error.response["Error"]["Code"] == "PreconditionFailed":
            return "skipped"

        raise

    return "uploaded"


def ingest_table(s3, table: str, start: datetime, end: datetime) -> dict:
    if start is None or end is None or start >= end or end < INITIAL_CUTOFF:
        raise ValueError("Invalid extraction interval")

    watermark = TABLES[table]
    is_initial_load = watermark is not None and end == INITIAL_CUTOFF
    is_incremental = watermark is not None and not is_initial_load

    partition = "initial" if is_initial_load else f"extract_date={start.date()}"
    key = f"postgres/{table}/{partition}/data.parquet"

    result = s3.list_objects_v2(Bucket=RAW_BUCKET, Prefix=key, MaxKeys=1)
    if any(obj["Key"] == key for obj in result.get("Contents", [])):
        return {"table": table, "status": "skipped", "key": key}

    lower_bound = start - LOOKBACK if is_incremental else None
    with get_postgres_connection() as conn:
        rows, columns = extract_table(conn, table, start=lower_bound, end=end)

    if is_incremental and not rows:
        return {"table": table, "status": "no_changes", "extracted_rows": 0}

    data = to_parquet(to_arrow_table(rows, columns))
    status = upload_parquet(s3, RAW_BUCKET, key, data)
    return {
        "table": table,
        "status": status,
        "extracted_rows": len(rows),
        "key": key,
    }
