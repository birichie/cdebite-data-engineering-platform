import pyarrow as pa
import pyarrow.parquet as pq
from botocore.exceptions import ClientError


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
