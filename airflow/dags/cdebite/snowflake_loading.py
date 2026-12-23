from io import BytesIO

from cdebite.config import RAW_BUCKET
from cdebite.s3_ingestion import list_parquet_files


def stage_file(s3, cursor, key: str, etag: str):
    folder, filename = key.rsplit("/", 1)

    response = s3.get_object(
        Bucket=RAW_BUCKET,
        Key=key,
        IfMatch=etag,
    )

    with response["Body"] as body:
        data = BytesIO(body.read())

    cursor.execute(
        f"""
        PUT file:///{filename}
        @RAW_STAGE/{folder}/
        AUTO_COMPRESS = FALSE
        OVERWRITE = TRUE
        """,
        file_stream=data,
    )

    result = cursor.fetchone()

    if result[6] not in ("UPLOADED", "SKIPPED"):
        raise RuntimeError(f"Failed to stage {key}: {result[7]}")


def load_dataset(s3, conn, source: str, dataset: str) -> dict:
    prefix = f"{source}/{dataset}/"
    table = f"LANDING.{source}_{dataset}".upper()

    files = list(list_parquet_files(s3, RAW_BUCKET, prefix))

    if not files:
        raise ValueError(f"No Parquet files found under {prefix}")

    loaded = rows = 0

    with conn.cursor() as cursor:
        cursor.execute(f"""
            CREATE TABLE IF NOT EXISTS {table} (
                raw_data VARIANT,
                source_file VARCHAR,
                loaded_at TIMESTAMP_LTZ,
                source_etag VARCHAR
            )
        """)

        cursor.execute(f"""
            ALTER TABLE {table}
            ADD COLUMN IF NOT EXISTS source_etag VARCHAR
        """)

        cursor.execute(f"""
            SELECT DISTINCT source_file, source_etag
            FROM {table}
        """)

        existing = dict(cursor.fetchall())

        for obj in files:
            key = obj["Key"]
            etag = obj["ETag"]

            if key in existing:
                if existing[key] == etag:
                    continue

                if existing[key] is None and source != "s3":
                    continue

            if not all(c.isalnum() or c in "_-=./" for c in key) or ".." in key:
                raise ValueError(f"Unexpected S3 key: {key}")

            stage_file(s3, cursor, key, etag)

            cursor.execute("BEGIN")

            try:
                if key in existing:
                    cursor.execute(
                        f"DELETE FROM {table} WHERE source_file = %s",
                        (key,),
                    )

                cursor.execute(
                    f"""
                    COPY INTO {table} (
                        raw_data,
                        source_file,
                        loaded_at,
                        source_etag
                    )
                    FROM (
                        SELECT
                            $1,
                            METADATA$FILENAME,
                            METADATA$START_SCAN_TIME,
                            %s
                        FROM @RAW_STAGE
                    )
                    FILES = (%s)
                    FORCE = TRUE
                    ON_ERROR = ABORT_STATEMENT
                    """,
                    (etag, key),
                )

                result = cursor.fetchall()

                if len(result) != 1 or result[0][1] != "LOADED" or not result[0][3]:
                    raise ValueError(f"Expected one non-empty file: {key}")

                conn.commit()

            except Exception:
                conn.rollback()
                raise

            loaded += 1
            rows += result[0][3]

    return {
        "table": table,
        "discovered": len(files),
        "loaded": loaded,
        "skipped": len(files) - loaded,
        "rows_loaded": rows,
    }