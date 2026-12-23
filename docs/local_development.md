# Local development

The local Airflow environment uses Docker Compose, PostgreSQL 16 and LocalExecutor.

All commands should be run from the repository root using Bash.

## Prerequisites

- Docker Engine and Docker Compose
- AWS CLI v2
- jq
- Access to the source S3 bucket and the project's SSM parameters
- Supabase CA certificate saved at `~/.postgresql/supabase-ca.crt`

## Build the Airflow image

```bash
docker build -t cdebite-airflow:dev docker/airflow
```

Rebuild the image whenever the Dockerfile or its dependencies change.

## AWS profiles

| Profile | Purpose |
|---|---|
| `cde-provider` | Read from the source S3 bucket |
| `cdebite-dev` | Access Parameter Store and assume the ingestion role |
| `cdebite-ingestion` | Read and write to the raw S3 bucket |

Configure the ingestion profile once after provisioning the IAM role.

```bash
aws configure set role_arn arn:aws:iam::800437751234:role/cdebite-dev-ingestion --profile cdebite-ingestion
aws configure set source_profile cdebite-dev --profile cdebite-ingestion
aws configure set region eu-north-1 --profile cdebite-ingestion
```

## Configure credentials

Airflow credentials are stored as a SecureString in AWS Systems Manager Parameter Store.

```bash
export AIRFLOW_UID="$(id -u)"

AIRFLOW_SECRETS=$(aws ssm get-parameter \
    --name "/cdebite/local/airflow/bootstrap" \
    --with-decryption \
    --query "Parameter.Value" \
    --output text \
    --profile cdebite-dev \
    --region eu-north-1)
```

Export the values required by Docker Compose.

```bash
CDE_DB_ADMIN=$(jq -er '.db_admin' <<< "$AIRFLOW_SECRETS")
CDE_DB_APP=$(jq -er '.db_app' <<< "$AIRFLOW_SECRETS")
CDE_FERNET=$(jq -er '.fernet' <<< "$AIRFLOW_SECRETS")
CDE_API_KEY=$(jq -er '.api_key' <<< "$AIRFLOW_SECRETS")
CDE_JWT=$(jq -er '.jwt' <<< "$AIRFLOW_SECRETS")

export CDE_DB_ADMIN CDE_DB_APP CDE_FERNET CDE_API_KEY CDE_JWT
export CDE_DB_URL="postgresql+psycopg://airflow_app:${CDE_DB_APP}@postgres:5432/airflow"

unset AIRFLOW_SECRETS
```

The scheduler uses separate AWS profiles for the source and destination buckets.
Both profiles are supplied through Docker Compose secrets.

```bash
aws_profile_ini() {
    aws configure export-credentials --profile "$1" --format process |
        jq -er --arg header "$2" '
            select(.AccessKeyId and .SecretAccessKey) |
            "[\($header)]",
            "aws_access_key_id=\(.AccessKeyId)",
            "aws_secret_access_key=\(.SecretAccessKey)",
            if .SessionToken then "aws_session_token=\(.SessionToken)" else empty end'
}

CDE_AWS_SOURCE_CREDENTIALS=$(aws_profile_ini cde-provider cde-provider)
CDE_AWS_CONFIG=$(aws_profile_ini cdebite-ingestion "profile cdebite-ingestion")

export CDE_AWS_SOURCE_CREDENTIALS CDE_AWS_CONFIG
```

## Start Airflow

```bash
docker compose up -d
docker compose ps -a
```

The `airflow-init` container runs the metadata database migrations and exits with code 0 on success.

Once the containers are running, clear the credentials from the shell.

```bash
unset CDE_DB_ADMIN CDE_DB_APP CDE_DB_URL CDE_FERNET CDE_API_KEY CDE_JWT
unset CDE_AWS_SOURCE_CREDENTIALS CDE_AWS_CONFIG
```

Airflow is available at http://localhost:8080. Sign in as `admin` using the generated password.

```bash
docker compose exec airflow-api-server \
    cat /opt/airflow/simple_auth_manager_passwords.json.generated
```

## Refresh AWS credentials

The ingestion role uses temporary credentials. When the session expires,
repeat the credential configuration and recreate the scheduler.

```bash
docker compose up -d --no-deps --force-recreate airflow-scheduler
```

Wait for active tasks to finish before recreating the scheduler.
Clear the exported credentials afterwards.

## Common commands

Set the Airflow user ID when opening a new terminal session.

```bash
export AIRFLOW_UID="$(id -u)"
```

Check Airflow health.

```bash
curl -fsS http://localhost:8080/api/v2/monitor/health | jq
```

The triggerer is not deployed in the local environment.

View scheduler logs.

```bash
docker compose logs -f airflow-scheduler
```

Stop and resume existing containers.

```bash
docker compose stop
docker compose start
```

Running `docker compose down` removes the containers. Repeat the credential configuration before recreating them.

Avoid `docker compose down -v` unless you intend to delete the local metadata and log volumes.

## Snowflake

Terraform provisions the development warehouse, database, schemas,
roles, internal stage and Airflow service user.

Snowflake uses key-pair authentication. Keep the private keys outside
the repository:

- `~/.snowflake/keys/terraform.p8`
- `~/.snowflake/keys/airflow.p8`

The Terraform service user is bootstrapped separately. Supply its key
passphrase through `SNOWFLAKE_PRIVATE_KEY_PASSPHRASE` when running Terraform.

Configure the `snowflake_default` connection in Airflow:

| Setting | Value |
|---|---|
| Connection type | Snowflake |
| Account | KWZGAMH-XI46687 |
| Login | SVC_AIRFLOW |
| Password | Private key passphrase |
| Database | CDEBITE_DEV |
| Schema | LANDING |
| Warehouse | CDEBITE_DEV_WH |
| Role | CDEBITE_LOADER |
| Private key file | /run/secrets/snowflake_key |

## Load Snowflake

The `load_snowflake` DAG transfers Parquet files from the raw S3 bucket
to the Snowflake internal stage and loads them into LANDING tables.

Each record retains its source file, load timestamp and source ETag
where available. Unchanged files are skipped. Changed S3 files are
replaced within a transaction.

Trigger the DAG manually:

```bash
docker compose exec airflow-scheduler airflow dags trigger load_snowflake
```