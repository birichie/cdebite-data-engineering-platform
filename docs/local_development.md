# Local development

The local Airflow environment uses Docker Compose, PostgreSQL 16 and LocalExecutor.

All commands should be run from the repository root using Bash.

## Prerequisites

- Docker Engine and Docker Compose
- AWS CLI v2
- jq
- An authenticated AWS profile with permission to read the project's SSM parameters

## Build the Airflow image

```bash
docker build -t cdebite-airflow:dev docker/airflow
```

Rebuild the image whenever the Dockerfile or its dependencies change.

## Configure credentials

Airflow credentials are stored as a SecureString in AWS Systems Manager Parameter Store.

```bash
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
export CDE_DB_ADMIN=$(jq -r '.db_admin' <<< "$AIRFLOW_SECRETS")
export CDE_DB_APP=$(jq -r '.db_app' <<< "$AIRFLOW_SECRETS")
export CDE_FERNET=$(jq -r '.fernet' <<< "$AIRFLOW_SECRETS")
export CDE_API_KEY=$(jq -r '.api_key' <<< "$AIRFLOW_SECRETS")
export CDE_JWT=$(jq -r '.jwt' <<< "$AIRFLOW_SECRETS")

export CDE_DB_URL="postgresql+psycopg://airflow_app:${CDE_DB_APP}@postgres:5432/airflow"

unset AIRFLOW_SECRETS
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
```

Airflow is available at http://localhost:8080. Sign in as `admin` using the generated password.

```bash
docker compose exec airflow-api-server \
    cat /opt/airflow/simple_auth_manager_passwords.json.generated
```

## Common commands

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