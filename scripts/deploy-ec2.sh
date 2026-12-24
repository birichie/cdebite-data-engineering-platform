#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export AIRFLOW_IMAGE="${1:?Supply the ECR image reference}"
export AIRFLOW_UID=50000 AWS_DEFAULT_REGION=eu-north-1
docker image inspect "$AIRFLOW_IMAGE" >/dev/null

scheduler=cdebite-airflow-scheduler-1
running=$(docker ps -q --filter "name=^/$scheduler$")
if [[ -n "$running" ]]; then
  docker exec "$scheduler" airflow dags list-runs cdebite_pipeline -o json |
    jq -e 'type == "array" and all(.[]; .state != "running" and .state != "queued")' >/dev/null ||
    { echo "Cannot confirm pipeline is idle"; exit 1; }
fi

mkdir -p airflow/include
install -m 644 config/dbt-profile.yml dbt/cdebite/profiles.yml

umask 077
secrets=/opt/cdebite/secrets
install -d -m 700 "$secrets"
prefix=/cdebite/deploy

parameter() {
    aws ssm get-parameter --name "$prefix/$1" --with-decryption --output json |
        jq -er '.Parameter.Value | select(length > 0)'
}

bootstrap=$(parameter bootstrap)
CDE_DB_ADMIN=$(jq -er .db_admin <<< "$bootstrap")
CDE_DB_APP=$(jq -er .db_app <<< "$bootstrap")
CDE_FERNET=$(jq -er .fernet <<< "$bootstrap")
CDE_API_KEY=$(jq -er .api_key <<< "$bootstrap")
CDE_JWT=$(jq -er .jwt <<< "$bootstrap")
export CDE_DB_ADMIN CDE_DB_APP CDE_FERNET CDE_API_KEY CDE_JWT
export CDE_DB_URL="postgresql+psycopg://airflow_app:${CDE_DB_APP}@postgres:5432/airflow"

CDE_AWS_SOURCE_CREDENTIALS=$(parameter aws_source_credentials)
DBT_ENV_SECRET_KEY_PASSPHRASE=$(parameter dbt_passphrase)
export CDE_AWS_SOURCE_CREDENTIALS DBT_ENV_SECRET_KEY_PASSPHRASE
tmp=$(mktemp -d "$secrets/prepare.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
parameter sheet_ids > "$tmp/sheets.env"
# One entry per sheet. Reject duplicate keys and unrelated Compose settings.
if [[ $(grep -c . "$tmp/sheets.env") != 4 ]]; then
    echo "Expected four Google Sheet IDs" >&2
    exit 1
fi
id='[a-zA-Z0-9_-]+'
for name in COURIER_SHIFTS MARKETING_CAMPAIGNS RESTAURANT_CONTRACTS SUPPORT_REFUNDS; do
    if ! grep -Eq "^${name}_SHEET_ID=($id|'$id'|\"$id\")$" "$tmp/sheets.env"; then
        echo "Missing or invalid ${name}_SHEET_ID" >&2
        exit 1
    fi
done

parameter supabase_ca > "$tmp/supabase-ca.crt"
parameter airflow_key > "$tmp/airflow.p8"
parameter dbt_key > "$tmp/dbt.p8"
cp config/google-wif.json "$tmp/google.json"
parameter airflow_passphrase | jq -Rce '{
  snowflake_default: {
    conn_type:"snowflake", login:"SVC_AIRFLOW", password:., schema:"LANDING",
    extra:{account:"KWZGAMH-XI46687",database:"CDEBITE_DEV",warehouse:"CDEBITE_DEV_WH",
           role:"CDEBITE_LOADER",private_key_file:"/run/secrets/snowflake_key"}
  }
}' > "$tmp/connections.json"

chmod 400 "$tmp"/*
chown 50000:0 "$tmp"/*
mv "$tmp"/* "$secrets/"

compose=(docker compose --env-file "$secrets/sheets.env" -f compose.yaml -f compose.ec2.yaml)
"${compose[@]}" config --quiet
"${compose[@]}" up -d
"${compose[@]}" ps -a

airflow_ready() {
    curl -fsS --max-time 4 http://127.0.0.1:8080/api/v2/monitor/health |
        jq -e '[.metadatabase, .scheduler, .dag_processor] | all(.status == "healthy")' >/dev/null || return 1

    docker exec "$scheduler" airflow dags list-import-errors -o json |
        jq -e 'type == "array" and length == 0' >/dev/null || return 1

    docker exec "$scheduler" airflow dags list -o json |
        jq -e 'any(.[]; .dag_id == "cdebite_pipeline")' >/dev/null
}

for attempt in {1..30}; do
    if airflow_ready; then
        exit 0
    fi
    sleep 5
done
echo "Airflow health, imports or pipeline registration failed" >&2
exit 1
