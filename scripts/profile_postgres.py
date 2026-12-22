import json

import boto3
import psycopg
from psycopg import sql


AWS_PROFILE = "cde-provider"
AWS_REGION = "eu-central-1"
PARAMETER_NAME = "/production/supabase/database/credentials"
POSTGRES_SCHEMA = "cde_capstone_project"


def get_database_credentials(session):
    response = session.client("ssm").get_parameter(
        Name=PARAMETER_NAME, WithDecryption=True
    )
    return json.loads(response["Parameter"]["Value"])


def create_postgres_connection(credentials):
    conn = psycopg.connect(
        host=credentials["host"],
        port=5432,
        dbname=credentials["database_name"],
        user=credentials["username"],
        password=credentials["password"],
        sslmode="verify-full",
        connect_timeout=15,
        application_name="cdebite_source_profiling",
    )
    conn.read_only = True
    return conn


def profile_tables(conn):
    query = """
        SELECT table_name
        FROM information_schema.tables
        WHERE table_schema = %s AND table_type = 'BASE TABLE'
        ORDER BY table_name
    """
    tables = [name for (name,) in conn.execute(query, (POSTGRES_SCHEMA,))]
    if not tables:
        raise ValueError(f"No accessible tables found in schema {POSTGRES_SCHEMA}")

    print(f"\n{POSTGRES_SCHEMA} — {len(tables)} tables")
    print(f"{'Table':<25} {'Rows':>12}")
    total = 0
    for table in tables:
        name = sql.Identifier(POSTGRES_SCHEMA, table)
        count_query = sql.SQL("SELECT COUNT(*) FROM {}").format(name)
        count = conn.execute(count_query).fetchone()[0]
        print(f"{table:<25} {count:>12,}")
        total += count
    print(f"{'Total':<25} {total:>12,}")


def profile_columns(conn):
    query = """
        SELECT table_name, column_name, data_type, is_nullable,
               character_maximum_length, numeric_precision, numeric_scale
        FROM information_schema.columns
        WHERE table_schema = %s
        ORDER BY table_name, ordinal_position
    """
    current_table = None
    dates = []
    for table, name, dtype, nullable, length, precision, scale in conn.execute(
        query, (POSTGRES_SCHEMA,)
    ):
        if table != current_table:
            print(f"\nTable: {table}")
            print(f"{'Column':<28}{'Data type':<32}Nullable")
            current_table = table

        if dtype in ("date", "timestamp with time zone", "timestamp without time zone"):
            dates.append((table, name, dtype, nullable))
        elif dtype == "numeric" and precision is not None:
            dtype = f"numeric({precision},{scale})"
        elif length is not None:
            dtype = f"{dtype}({length})"
        print(f"{name:<28}{dtype:<32}{nullable}")

    print("\nTimestamp and date columns")
    print(f"{'Table':<20}{'Column':<25}{'Data type':<32}Nullable")
    for table, name, dtype, nullable in dates:
        print(f"{table:<20}{name:<25}{dtype:<32}{nullable}")


def profile_constraints(conn):
    query = """
        SELECT tbl.relname, pg_get_constraintdef(con.oid)
        FROM pg_catalog.pg_constraint con
        JOIN pg_catalog.pg_class tbl ON tbl.oid = con.conrelid
        JOIN pg_catalog.pg_namespace ns ON ns.oid = tbl.relnamespace
        WHERE ns.nspname = %s AND con.contype IN ('p', 'f', 'u')
        ORDER BY tbl.relname, con.contype, con.conname
    """
    print("\nDatabase constraints")
    constraints = conn.execute(query, (POSTGRES_SCHEMA,)).fetchall()
    if not constraints:
        print("No matching constraints found.")
    for table, definition in constraints:
        print(f"{table:<20}{definition}")


def profile_table_sizes(conn):
    query = """
        SELECT tbl.relname,
               pg_size_pretty(pg_table_size(tbl.oid)),
               pg_size_pretty(pg_indexes_size(tbl.oid)),
               pg_size_pretty(pg_total_relation_size(tbl.oid))
        FROM pg_catalog.pg_class tbl
        JOIN pg_catalog.pg_namespace ns ON ns.oid = tbl.relnamespace
        WHERE ns.nspname = %s AND tbl.relkind = 'r'
        ORDER BY pg_total_relation_size(tbl.oid) DESC
    """
    print("\nTable storage sizes")
    print(f"{'Table':<20}{'Table size':<18}{'Index size':<18}Total size")
    for table, size, indexes, total in conn.execute(query, (POSTGRES_SCHEMA,)):
        print(f"{table:<20}{size:<18}{indexes:<18}{total}")


def main():
    session = boto3.Session(profile_name=AWS_PROFILE, region_name=AWS_REGION)
    credentials = get_database_credentials(session)
    with create_postgres_connection(credentials) as conn:
        profile_tables(conn)
        profile_columns(conn)
        profile_constraints(conn)
        profile_table_sizes(conn)


if __name__ == "__main__":
    main()
