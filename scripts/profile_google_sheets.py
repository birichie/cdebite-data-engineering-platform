import os
from collections import Counter

import google.auth
from googleapiclient.discovery import build
from googleapiclient.errors import HttpError


SCOPES = [
    "https://www.googleapis.com/auth/spreadsheets.readonly"
]

SPREADSHEETS = {
    "courier_shifts_incentives": os.environ["COURIER_SHIFTS_SHEET_ID"],
    "marketing_campaigns_promos": os.environ["MARKETING_CAMPAIGNS_SHEET_ID"],
    "restaurant_commission_contracts": os.environ["RESTAURANT_CONTRACTS_SHEET_ID"],
    "support_refunds_disputes": os.environ["SUPPORT_REFUNDS_SHEET_ID"],
}


def create_sheets_client():
    credentials, _ = google.auth.default(scopes=SCOPES)

    return build(
        "sheets",
        "v4",
        credentials=credentials,
        cache_discovery=False,
    )


def inspect_sample_record(headers, rows):
    if not rows:
        return

    print("\nSample record and Python data types:")

    for index, header in enumerate(headers):
        value = rows[0][index] if index < len(rows[0]) else None

        print(
            f"  {header}: {value!r} "
            f"({type(value).__name__})"
        )


def profile_spreadsheet(service, dataset_name, spreadsheet_id):
    spreadsheet = (
        service.spreadsheets()
        .get(
            spreadsheetId=spreadsheet_id,
            fields="properties(title),sheets(properties(title,sheetType))",
        )
        .execute()
    )

    print("\n" + "=" * 60)
    print(f"Dataset: {dataset_name}")
    print("=" * 60)

    print(f"Spreadsheet title: {spreadsheet['properties']['title']}")
    print(f"Total worksheets: {len(spreadsheet['sheets'])}")

    for sheet in spreadsheet["sheets"]:
        properties = sheet["properties"]
        sheet_name = properties["title"]

        if properties.get("sheetType") != "GRID":
            print(f"\nSkipping non-grid worksheet: {sheet_name}")
            continue

        escaped_name = sheet_name.replace("'", "''")

        result = (
            service.spreadsheets()
            .values()
            .get(
                spreadsheetId=spreadsheet_id,
                range=f"'{escaped_name}'",
                valueRenderOption="UNFORMATTED_VALUE",
            )
            .execute()
        )

        values = result.get("values", [])

        print(f"\nWorksheet: {sheet_name}")

        if not values:
            print("Worksheet is empty.")
            continue

        column_count = max(len(row) for row in values)

        headers = [str(value).strip() for value in values[0]]
        headers += [""] * (column_count - len(headers))

        rows = values[1:]

        populated_rows = sum(
            any(str(value).strip() for value in row)
            for row in rows
        )

        duplicate_headers = [
            header
            for header, count in Counter(headers).items()
            if count > 1 and header
        ]

        missing_headers = headers.count("")

        print("\nColumns:")

        for index, header in enumerate(headers, start=1):
            print(f"  {index}. {header or '[Missing header]'}")

        print("\nDataset Summary:")
        print(f"Total records: {populated_rows:,}")
        print(f"Total columns: {column_count}")
        print(f"Empty rows: {len(rows) - populated_rows}")
        print(f"Missing headers: {missing_headers}")
        print(f"Duplicate headers: {duplicate_headers or 'None'}")

        inspect_sample_record(headers, rows)


def main():
    service = create_sheets_client()

    for dataset_name, spreadsheet_id in SPREADSHEETS.items():
        if not spreadsheet_id.strip():
            print(f"\nMissing spreadsheet ID for {dataset_name}")
            continue

        try:
            profile_spreadsheet(
                service,
                dataset_name,
                spreadsheet_id,
            )

        except HttpError as error:
            print(f"\nFailed to access {dataset_name}")
            print(f"HTTP status: {error.resp.status}")
            print(f"Reason: {error.reason}")


if __name__ == "__main__":
    main()