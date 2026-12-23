"""Run in the scheduler after a successful load. Only aggregate counts are printed."""
from datetime import datetime, timezone

from airflow.providers.snowflake.hooks.snowflake import SnowflakeHook
from cdebite.postgres_ingestion import SCHEMA, get_postgres_connection


def compare(source, loaded, cutoff):
    missing = sum(key not in loaded for key, ts in source.items() if ts and ts < cutoff)
    stale = sum(key in loaded and (not loaded[key] or loaded[key] < ts)
                for key, ts in source.items() if ts and ts < cutoff)
    absent = len(loaded.keys() - source.keys())
    return missing, stale, absent


def main():
    cutoff = datetime.now(timezone.utc).replace(hour=0, minute=0, second=0, microsecond=0)
    hook = SnowflakeHook(snowflake_conn_id="snowflake_default")
    differences = False
    with get_postgres_connection() as pg, hook.get_conn() as sf, sf.cursor() as cur:
        for table, key in (("users", "user_id"), ("restaurants", "restaurant_id"),
                           ("orders", "order_id"), ("payments", "payment_id")):
            rows = pg.execute(f"select {key}, updated_at from {SCHEMA}.{table}")
            source = {str(row[key]): row["updated_at"] for row in rows}
            cur.execute(f"""
                select raw_data:{key}::varchar, max(raw_data:updated_at::timestamp_ltz)
                from landing.postgres_{table}
                group by 1
            """)
            missing, stale, absent = compare(source, dict(cur.fetchall()), cutoff)
            unknown = sum(ts is None for ts in source.values())
            print(table, f"{missing=} {stale=} {absent=} {unknown=}")
            differences |= bool(missing or stale or absent or unknown)
    if differences:
        raise SystemExit("Investigate differences before correcting any records.")


if __name__ == "__main__":
    main()
