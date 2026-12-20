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

    pages = paginator.paginate(
        Bucket=bucket,
        Prefix=prefix,
    )

    for page in pages:
        for obj in page.get("Contents", []):
            if obj["Key"].endswith(".parquet"):
                yield obj


def inspect_parquet_file(filesystem, bucket, key):
    """Extract schema and metadata from a Parquet file."""

    file_path = f"{bucket}/{key}"

    with filesystem.open_input_file(file_path) as file:
        parquet_file = pq.ParquetFile(file)

        metadata = parquet_file.metadata
        schema = parquet_file.schema_arrow

        compression_types = set()

        for i in range(metadata.num_row_groups):
            row_group = metadata.row_group(i)

            for j in range(row_group.num_columns):
                column = row_group.column(j)
                compression_types.add(column.compression)

        return {
            "file": key,
            "row_count": metadata.num_rows,
            "column_count": len(schema),
            "row_groups": metadata.num_row_groups,
            "compression": compression_types,
            "schema": schema,
        }


def profile_dataset(s3_client, filesystem, dataset):
    """Profile all Parquet files belonging to a dataset."""

    prefix = f"{BASE_PREFIX}{dataset}/"

    file_count = 0
    total_bytes = 0
    total_rows = 0
    total_row_groups = 0

    reference_schema = None
    schema_mismatches = []
    compression_types = set()

    print("\n" + "=" * 60)
    print(f"Dataset: {dataset}")
    print("=" * 60)

    for obj in list_parquet_objects(
        s3_client,
        BUCKET_NAME,
        prefix,
    ):
        profile = inspect_parquet_file(
            filesystem,
            BUCKET_NAME,
            obj["Key"],
        )

        # Aggregate dataset statistics
        file_count += 1
        total_bytes += obj["Size"]
        total_rows += profile["row_count"]
        total_row_groups += profile["row_groups"]

        compression_types.update(profile["compression"])

        # Establish the first file as the reference schema
        if reference_schema is None:
            reference_schema = profile["schema"]

        # Check subsequent files for schema differences
        elif not reference_schema.equals(
            profile["schema"],
            check_metadata=False,
        ):
            schema_mismatches.append(obj["Key"])

    if file_count == 0:
        raise ValueError(f"No Parquet files found under {prefix}")

    # Display the reference schema
    print("\nSchema:")

    for field in reference_schema:
        print(
            f"  {field.name}: {field.type} "
            f"| nullable={field.nullable}"
        )

    # Display dataset statistics
    print("\nDataset Summary:")
    print(f"Total files: {file_count}")
    print(f"Total size: {total_bytes / (1024 ** 2):.2f} MiB")
    print(f"Total rows: {total_rows:,}")
    print(f"Total columns: {len(reference_schema)}")
    print(f"Total row groups: {total_row_groups}")
    print(f"Compression: {', '.join(sorted(compression_types))}")

    # Display schema consistency results
    print("\nSchema Validation:")

    if schema_mismatches:
        print(f"Schema mismatches: {len(schema_mismatches)}")

        for key in schema_mismatches:
            print(f"  {key}")

    else:
        print("Schema consistent across all files.")


def main():
    """Initialise AWS connectivity and profile all datasets."""

    session = boto3.Session(profile_name=AWS_PROFILE)

    s3_client = session.client("s3")

    filesystem = create_s3_filesystem(session)

    for dataset in DATASETS:
        profile_dataset(
            s3_client,
            filesystem,
            dataset,
        )


if __name__ == "__main__":
    main()