# Sourced by the official Postgres entrypoint on a new local volume only.
# Let psql hash the password before sending it to PostgreSQL.
(
    set -eu
    psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres <<'SQL'
CREATE ROLE airflow_app LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE;
CREATE DATABASE airflow OWNER airflow_app;
REVOKE ALL ON DATABASE airflow FROM PUBLIC;
SQL
    password=$(cat /run/secrets/db_app)
    test -n "$password"
    printf '%s\n%s\n' "$password" "$password" |
        psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres -c '\password airflow_app'
)
