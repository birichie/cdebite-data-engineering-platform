import boto3
import pyarrow.parquet as pq
from pyarrow import fs


AWS_PROFILE = "cde-provider"
BUCKET_NAME = "cde-capstone-project"
BASE_PREFIX = "cdebite/"

DATASETS = [
    "app_events",
    "driver_gps_pings",
]


def create_s3_filesystem(session):
    """Create a PyArrow S3 filesystem using the existing AWS session."""

    credentials = session.get_credentials()

    if credentials is None:
        raise RuntimeError("AWS credentials could not be resolved.")

    credentials = credentials.get_frozen_credentials()

    return fs.S3FileSystem(
        access_key=credentials.access_key,
        secret_key=credentials.secret_key,
        session_token=credentials.token,
        region=session.region_name,
    )


def list_parquet_objects(s3_client, bucket, prefix):
    """Discover Parquet objects under an S3 prefix."""

    paginator = s3_client.get_paginator("list_objects_v2")

    for page in paginator.paginate(Bucket=bucket, Prefix=prefix):
        for obj in page.get("Contents", []):
            if obj["Key"].endswith(".parquet"):
                yield obj


def profile_dataset(s3_client, filesystem, dataset):
    prefix = f"{BASE_PREFIX}{dataset}/"
    file_count = total_bytes = total_rows = total_row_groups = 0
    reference_schema = None
    schema_mismatches = []
    compression_types = set()

    for obj in list_parquet_objects(s3_client, BUCKET_NAME, prefix):
        key = obj["Key"]
        with filesystem.open_input_file(f"{BUCKET_NAME}/{key}") as file:
            parquet = pq.ParquetFile(file)
            schema = parquet.schema_arrow
            metadata = parquet.metadata

        file_count += 1
        total_bytes += obj["Size"]
        total_rows += metadata.num_rows
        total_row_groups += metadata.num_row_groups
        for i in range(metadata.num_row_groups):
            group = metadata.row_group(i)
            for j in range(group.num_columns):
                compression_types.add(group.column(j).compression)

        if reference_schema is None:
            reference_schema = schema
        elif not reference_schema.equals(schema, check_metadata=False):
            schema_mismatches.append(key)

    if reference_schema is None:
        raise ValueError(f"No Parquet files found under {prefix}")

    print(f"\nDataset: {dataset}")
    for field in reference_schema:
        print(f"  {field.name}: {field.type} | nullable={field.nullable}")

    print("\nDataset Summary:")
    print(f"Total files: {file_count}")
    print(f"Total size: {total_bytes / (1024 ** 2):.2f} MiB")
    print(f"Total rows: {total_rows:,}")
    print(f"Total columns: {len(reference_schema)}")
    print(f"Total row groups: {total_row_groups}")
    print(f"Compression: {', '.join(sorted(compression_types))}")

    print("\nSchema Validation:")

    if schema_mismatches:
        print(f"Schema mismatches: {len(schema_mismatches)}")

        for key in schema_mismatches:
            print(f"  {key}")

    else:
        print("Schema consistent across all files.")


def main():
    session = boto3.Session(profile_name=AWS_PROFILE)
    s3_client = session.client("s3")
    filesystem = create_s3_filesystem(session)

    for dataset in DATASETS:
        profile_dataset(s3_client, filesystem, dataset)


if __name__ == "__main__":
    main()
