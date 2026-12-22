SOURCE_BUCKET = "cde-capstone-project"
RAW_BUCKET = "cdebite-dev-raw-800437751234"


def list_parquet_files(client, bucket: str, prefix: str):
    paginator = client.get_paginator("list_objects_v2")

    for page in paginator.paginate(Bucket=bucket, Prefix=prefix):
        for obj in page.get("Contents", []):
            if obj["Key"].endswith(".parquet"):
                yield obj


def ingest_dataset(source, destination, dataset: str) -> dict[str, int]:
    source_prefix = f"cdebite/{dataset}/"
    raw_prefix = f"s3/{dataset}/"

    existing = {
        obj["Key"] for obj in list_parquet_files(destination, RAW_BUCKET, raw_prefix)
    }

    copied = skipped = 0

    for obj in list_parquet_files(source, SOURCE_BUCKET, source_prefix):
        key = obj["Key"]
        raw_key = raw_prefix + key.removeprefix(source_prefix)
        etag = obj["ETag"]

        if raw_key in existing:
            current = destination.head_object(Bucket=RAW_BUCKET, Key=raw_key)

            if current["Metadata"].get("source-etag") == etag:
                skipped += 1
                continue

            condition = {"IfMatch": current["ETag"]}
        else:
            condition = {"IfNoneMatch": "*"}

        response = source.get_object(Bucket=SOURCE_BUCKET, Key=key, IfMatch=etag)

        with response["Body"] as body:
            destination.put_object(
                Bucket=RAW_BUCKET,
                Key=raw_key,
                Body=body.read(),
                Metadata={"source-etag": etag},
                **condition,
            )

        copied += 1

    if copied + skipped == 0:
        raise ValueError(f"No Parquet files found under {source_prefix}")

    return {"copied": copied, "skipped": skipped}