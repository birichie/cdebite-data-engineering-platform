import os
from datetime import date

import google.auth
import pyarrow as pa
from googleapiclient.discovery import build
from googleapiclient.errors import HttpError

from cdebite.config import RAW_BUCKET
from cdebite.parquet import to_parquet, upload_parquet


SHEETS = {
    "courier_shifts_incentives": "COURIER_SHIFTS_SHEET_ID",
    "marketing_campaigns_promos": "MARKETING_CAMPAIGNS_SHEET_ID",
    "restaurant_commission_contracts": "RESTAURANT_CONTRACTS_SHEET_ID",
    "support_refunds_disputes": "SUPPORT_REFUNDS_SHEET_ID",
}

TEXT = pa.string()
NUMBER = pa.float64()

SCHEMAS = {
    "courier_shifts_incentives": pa.schema([
        ("shift_id", TEXT),
        ("courier_id", TEXT),
        ("city", TEXT),
        ("vehicle_type", TEXT),
        ("shift_start_ts", NUMBER),
        ("shift_end_ts", NUMBER),
        ("base_hourly_rate", NUMBER),
        ("peak_bonus_per_order", NUMBER),
    ]),
    "marketing_campaigns_promos": pa.schema([
        ("campaign_promo_id", TEXT),
        ("campaign_name", TEXT),
        ("promo_code", TEXT),
        ("discount_type", TEXT),
        ("discount_value", NUMBER),
        ("min_order_subtotal", NUMBER),
        ("start_date", NUMBER),
        ("end_date", NUMBER),
        ("target_city", TEXT),
    ]),
    "restaurant_commission_contracts": pa.schema([
        ("contract_id", TEXT),
        ("restaurant_id", TEXT),
        ("restaurant_name", TEXT),
        ("commission_pct", NUMBER),
        ("onboarding_fee", NUMBER),
        ("effective_from", NUMBER),
        ("effective_to", NUMBER),
    ]),
    "support_refunds_disputes": pa.schema([
        ("ticket_id", TEXT),
        ("order_id", TEXT),
        ("reason", TEXT),
        ("refund_amount", NUMBER),
        ("status", TEXT),
        ("created_at", NUMBER),
    ]),
}


def extract_sheet(dataset: str) -> pa.Table:
    sheet_id = os.environ[SHEETS[dataset]]
    schema = SCHEMAS[dataset]

    credentials, _ = google.auth.default(
        scopes=["https://www.googleapis.com/auth/spreadsheets.readonly"]
    )

    service = build("sheets", "v4", credentials=credentials, cache_discovery=False)
    sheets = service.spreadsheets()

    try:
        metadata = sheets.get(
            spreadsheetId=sheet_id,
            fields="properties(timeZone)",
        ).execute()

        response = sheets.values().get(
            spreadsheetId=sheet_id,
            range="'Sheet1'",
            valueRenderOption="UNFORMATTED_VALUE",
            dateTimeRenderOption="SERIAL_NUMBER",
        ).execute()

    except HttpError as error:
        raise RuntimeError(
            f"{dataset}: Sheets HTTP {error.resp.status}"
        ) from None

    values = response.get("values", [])

    if len(values) < 2:
        raise ValueError(f"{dataset}: missing header or data")

    headers = values[0]

    if sorted(headers) != sorted(schema.names):
        raise ValueError(f"{dataset}: unexpected column names")

    records = []

    for number, row in enumerate(values[1:], start=2):
        if len(row) > len(headers):
            raise ValueError(f"{dataset}: extra cells in row {number}")

        record = dict(zip(headers, row))

        if not record.get(schema.names[0]):
            raise ValueError(f"{dataset}: missing ID in row {number}")

        for field in schema:
            if field.type == NUMBER and record.get(field.name) == "":
                record[field.name] = None

        records.append(record)

    timezone = metadata["properties"]["timeZone"]
    schema = schema.with_metadata({"spreadsheet_timezone": timezone})

    return pa.Table.from_pylist(records, schema=schema)


def ingest_sheet(s3, dataset: str, extract_date: date) -> dict:
    key = f"google_sheets/{dataset}/extract_date={extract_date.isoformat()}/data.parquet"

    table = extract_sheet(dataset)
    data = to_parquet(table)
    status = upload_parquet(s3, RAW_BUCKET, key, data)

    return {
        "dataset": dataset,
        "status": status,
        "extracted_rows": table.num_rows,
        "key": key,
    }
