import json

import boto3
import psycopg
from psycopg import sql


AWS_PROFILE = "cde-provider"
AWS_REGION = "eu-central-1"

PARAMETER_NAME = "/production/supabase/database/credentials"

POSTGRES_PORT = 5432
POSTGRES_SCHEMA = "cde_capstone_project"


def get_database_credentials(session):
    """Retrieve database credentials from SSM Parameter Store."""

    ssm_client = session.client("ssm")

    response = ssm_client.get_parameter(
        Name=PARAMETER_NAME,
        WithDecryption=True,
    )

    return json.loads(response["Parameter"]["Value"])


def create_postgres_connection(credentials):
    """Establish a read-only PostgreSQL connection."""

    conn = psycopg.connect(
        host=credentials["host"],
        port=POSTGRES_PORT,
        dbname=credentials["database_name"],
        user=credentials["username"],
        password=credentials["password"],
        sslmode="verify-full",
        connect_timeout=15,
        application_name="cdebite_source_profiling",
    )

    conn.read_only = True

    return conn


def print_section(title):
    """Print a section heading."""

    print("\n" + "=" * 70)
    print(title)
    print("=" * 70)


def discover_tables(conn):
    """Discover application tables in the source schema."""

    query = """
        SELECT
            table_name
        FROM information_schema.tables
        WHERE table_schema = %s
          AND table_type = 'BASE TABLE'
        ORDER BY table_name;
    """

    with conn.cursor() as cursor:
        cursor.execute(query, (POSTGRES_SCHEMA,))

        tables = [row[0] for row in cursor.fetchall()]

    if not tables:
        raise ValueError(
            f"No accessible tables found in schema {POSTGRES_SCHEMA}"
        )

    print_section("1. TABLE DISCOVERY")

    for table in tables:
        print(f"{POSTGRES_SCHEMA}.{table}")

    print(f"\nTotal tables: {len(tables)}")

    return tables


def profile_table_counts(conn, tables):
    """Calculate exact record counts for each source table."""

    print_section("2. TABLE ROW COUNTS")

    total_rows = 0

    with conn.cursor() as cursor:

        for table in tables:

            query = sql.SQL("""
                SELECT COUNT(*)
                FROM {}.{}
            """).format(
                sql.Identifier(POSTGRES_SCHEMA),
                sql.Identifier(table),
            )

            cursor.execute(query)

            row_count = cursor.fetchone()[0]

            total_rows += row_count

            print(f"{table:<25} {row_count:>12,}")

    print("-" * 40)
    print(f"{'Total':<25} {total_rows:>12,}")


def profile_table_schemas(conn):
    """Inspect column names, data types and nullability."""

    print_section("3. TABLE SCHEMAS")

    query = """
        SELECT
            table_name,
            ordinal_position,
            column_name,
            data_type,
            is_nullable,
            character_maximum_length,
            numeric_precision,
            numeric_scale
        FROM information_schema.columns
        WHERE table_schema = %s
        ORDER BY
            table_name,
            ordinal_position;
    """

    with conn.cursor() as cursor:
        cursor.execute(query, (POSTGRES_SCHEMA,))

        columns = cursor.fetchall()

    current_table = None

    for row in columns:

        (
            table_name,
            position,
            column_name,
            data_type,
            is_nullable,
            max_length,
            precision,
            scale,
        ) = row

        if table_name != current_table:

            current_table = table_name

            print(f"\nTable: {table_name}")
            print("-" * 70)

            print(
                f"{'Column':<28}"
                f"{'Data type':<32}"
                f"{'Nullable':<10}"
            )

            print("-" * 70)

        if data_type == "numeric" and precision is not None:
            data_type = f"numeric({precision},{scale})"

        elif max_length is not None:
            data_type = f"{data_type}({max_length})"

        print(
            f"{column_name:<28}"
            f"{data_type:<32}"
            f"{is_nullable:<10}"
        )


def discover_constraints(conn):
    """Discover primary keys, foreign keys and unique constraints."""

    print_section("4. DATABASE CONSTRAINTS")

    query = """
        SELECT
            tbl.relname AS table_name,

            CASE con.contype
                WHEN 'p' THEN 'PRIMARY KEY'
                WHEN 'f' THEN 'FOREIGN KEY'
                WHEN 'u' THEN 'UNIQUE'
            END AS constraint_type,

            pg_get_constraintdef(con.oid) AS definition

        FROM pg_catalog.pg_constraint con

        JOIN pg_catalog.pg_class tbl
            ON con.conrelid = tbl.oid

        JOIN pg_catalog.pg_namespace ns
            ON tbl.relnamespace = ns.oid

        WHERE ns.nspname = %s
          AND con.contype IN ('p', 'f', 'u')

        ORDER BY
            tbl.relname,
            con.contype,
            con.conname;
    """

    with conn.cursor() as cursor:
        cursor.execute(query, (POSTGRES_SCHEMA,))

        constraints = cursor.fetchall()

    if not constraints:
        print("No matching constraints found.")
        return

    for table_name, constraint_type, definition in constraints:

        print(
            f"{table_name:<20}"
            f"{constraint_type:<16}"
            f"{definition}"
        )


def discover_timestamp_columns(conn):
    """Identify timestamp and date columns for incremental extraction."""

    print_section("5. TIMESTAMP AND DATE COLUMNS")

    query = """
        SELECT
            table_name,
            column_name,
            data_type,
            is_nullable

        FROM information_schema.columns

        WHERE table_schema = %s
          AND data_type IN (
              'timestamp without time zone',
              'timestamp with time zone',
              'date'
          )

        ORDER BY
            table_name,
            ordinal_position;
    """

    with conn.cursor() as cursor:
        cursor.execute(query, (POSTGRES_SCHEMA,))

        columns = cursor.fetchall()

    print(
        f"{'Table':<20}"
        f"{'Column':<25}"
        f"{'Data type':<32}"
        f"{'Nullable':<10}"
    )

    print("-" * 87)

    for table_name, column_name, data_type, is_nullable in columns:

        print(
            f"{table_name:<20}"
            f"{column_name:<25}"
            f"{data_type:<32}"
            f"{is_nullable:<10}"
        )


def profile_table_sizes(conn):
    """Retrieve PostgreSQL storage statistics."""

    print_section("6. TABLE STORAGE SIZES")

    query = """
        SELECT
            tbl.relname AS table_name,

            pg_size_pretty(
                pg_table_size(tbl.oid)
            ) AS table_size,

            pg_size_pretty(
                pg_indexes_size(tbl.oid)
            ) AS index_size,

            pg_size_pretty(
                pg_total_relation_size(tbl.oid)
            ) AS total_size

        FROM pg_catalog.pg_class tbl

        JOIN pg_catalog.pg_namespace ns
            ON tbl.relnamespace = ns.oid

        WHERE ns.nspname = %s
          AND tbl.relkind = 'r'

        ORDER BY pg_total_relation_size(tbl.oid) DESC;
    """

    with conn.cursor() as cursor:
        cursor.execute(query, (POSTGRES_SCHEMA,))

        sizes = cursor.fetchall()

    print(
        f"{'Table':<20}"
        f"{'Table size':<18}"
        f"{'Index size':<18}"
        f"{'Total size':<18}"
    )

    print("-" * 74)

    for table, table_size, index_size, total_size in sizes:

        print(
            f"{table:<20}"
            f"{table_size:<18}"
            f"{index_size:<18}"
            f"{total_size:<18}"
        )


def main():
    """Connect to Supabase and profile the source database."""

    session = boto3.Session(
        profile_name=AWS_PROFILE,
        region_name=AWS_REGION,
    )

    credentials = get_database_credentials(session)

    print("Database credentials retrieved successfully.")

    with create_postgres_connection(credentials) as conn:

        print("PostgreSQL connection established.")

        tables = discover_tables(conn)

        profile_table_counts(conn, tables)

        profile_table_schemas(conn)

        discover_constraints(conn)

        discover_timestamp_columns(conn)

        profile_table_sizes(conn)

    print("\nProfiling completed successfully.")


if __name__ == "__main__":
    main()