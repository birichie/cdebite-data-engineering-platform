#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export AIRFLOW_IMAGE="${1:?Supply the ECR image reference}"
export AIRFLOW_UID=50000 AWS_DEFAULT_REGION=eu-north-1
docker image inspect "$AIRFLOW_IMAGE" >/dev/null
mkdir -p airflow/include
install -m 644 config/dbt-profile.yml dbt/cdebite/profiles.yml

umask 077
secrets=/opt/cdebite/secrets
install -d -m 700 "$secrets"
parameter() {
    aws ssm get-parameter --name "$1" --with-decryption --output json |
        jq -er '.Parameter.Value | select(length > 0)'
}
bootstrap=$(parameter /cdebite/local/airflow/bootstrap)
CDE_DB_ADMIN=$(jq -er .db_admin <<< "$bootstrap")
CDE_DB_APP=$(jq -er .db_app <<< "$bootstrap")
CDE_FERNET=$(jq -er .fernet <<< "$bootstrap")
CDE_API_KEY=$(jq -er .api_key <<< "$bootstrap")
CDE_JWT=$(jq -er .jwt <<< "$bootstrap")
export CDE_DB_ADMIN CDE_DB_APP CDE_FERNET CDE_API_KEY CDE_JWT
export CDE_DB_URL="postgresql+psycopg://airflow_app:${CDE_DB_APP}@postgres:5432/airflow"
prefix=/cdebite/deploy
CDE_AWS_SOURCE_CREDENTIALS=$(parameter "$prefix/aws_source_credentials")
DBT_ENV_SECRET_KEY_PASSPHRASE=$(parameter "$prefix/dbt_passphrase")
export CDE_AWS_SOURCE_CREDENTIALS DBT_ENV_SECRET_KEY_PASSPHRASE
tmp=$(mktemp -d "$secrets/prepare.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
parameter "$prefix/sheet_ids" > "$tmp/sheets.env"
for name in COURIER_SHIFTS MARKETING_CAMPAIGNS RESTAURANT_CONTRACTS SUPPORT_REFUNDS; do
    grep -Eq "^${name}_SHEET_ID=['\"]?[a-zA-Z0-9_-]+['\"]?$" "$tmp/sheets.env" ||
        { echo "Missing or invalid ${name}_SHEET_ID"; exit 1; }
done
test "$(wc -l < "$tmp/sheets.env")" -ge 4
grep -Ev '^(COURIER_SHIFTS|MARKETING_CAMPAIGNS|RESTAURANT_CONTRACTS|SUPPORT_REFUNDS)_SHEET_ID=|^$' "$tmp/sheets.env" > /dev/null && exit 1
parameter "$prefix/supabase_ca" > "$tmp/supabase-ca.crt"
parameter "$prefix/airflow_key" > "$tmp/airflow.p8"
parameter "$prefix/dbt_key" > "$tmp/dbt.p8"
cp config/google-wif.json "$tmp/google.json"
parameter "$prefix/airflow_passphrase" | jq -Rce '{
  snowflake_default: {
    conn_type:"snowflake", login:"SVC_AIRFLOW", password:., schema:"LANDING",
    extra:{account:"KWZGAMH-XI46687",database:"CDEBITE_DEV",warehouse:"CDEBITE_DEV_WH",
           role:"CDEBITE_LOADER",private_key_file:"/run/secrets/snowflake_key"}
  }
}' > "$tmp/connections.json"
for file in "$tmp"/*; do
    chmod 400 "$file"
    chown 50000:0 "$file"
    mv "$file" "$secrets/"
done
compose=(docker compose --env-file "$secrets/sheets.env" -f compose.yaml -f compose.ec2.yaml)
"${compose[@]}" config --quiet
"${compose[@]}" up -d
"${compose[@]}" ps -a
