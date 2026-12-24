# Running Airflow on EC2

## First deployment

The configuration targets the original AWS account in `eu-north-1`. For a fork,
review the account IDs, state bucket, subnet, developer role, GitHub OIDC trust,
Google identity configuration and Snowflake account settings before applying.

1. Configure the AWS CLI profiles `cdebite-dev` (destination) and `cde-provider`
   (source). The source needs access to the Parquet files and the Supabase
   credentials in Parameter Store in `eu-central-1`.
2. For a fresh account, create the state bucket from `infra/terraform/bootstrap`
   using local state first. Restore the S3 backend configuration and run
   `terraform init -migrate-state`. Skip this step when the backend already exists.
3. Set up the Snowflake user `SVC_TERRAFORM` and role `CDEBITE_TERRAFORM`.
   Terraform reads `terraform.p8`, `airflow.pub` and `dbt.pub` from
   `~/.snowflake/keys/`. Set `AWS_PROFILE=cdebite-dev` and supply the encrypted
   key's passphrase through `SNOWFLAKE_PRIVATE_KEY_PASSPHRASE` in your shell.
4. In `infra/terraform/environments/dev`, run `terraform init`, review
   `terraform plan` and apply the intended changes. Run
   [grants.sql](../infra/snowflake/grants.sql) in Snowflake as SECURITYADMIN.
5. Configure Google Workload Identity Federation so the EC2 role can impersonate
   the Sheets reader in [google-wif.json](../config/google-wif.json). Share the
   four spreadsheets with that service account.

From the Ubuntu repository root, run `python3 scripts/setup_ec2_parameters.py`.
It overwrites six SecureStrings using the source profile, `~/.postgresql/supabase-ca.crt`,
the encrypted `airflow.p8` and `dbt.p8` keys and their passphrases. The script
requires non-expiring source credentials.

Create two additional SecureStrings in Parameter Store in `eu-north-1`:

- `/cdebite/deploy/bootstrap` holds a JSON object with `db_admin`, `db_app`,
  `fernet`, `api_key` and `jwt`. Use a valid Fernet key and URL-safe passwords.
- `/cdebite/deploy/sheet_ids` holds the four filled-in `NAME=value` lines from
  [.env.example](../.env.example). Omit the comment.

## Deploy

Set the instance ID after provisioning or replacing the host. Run from the repository root.

```bash
gh variable set AIRFLOW_INSTANCE_ID --body "$(terraform -chdir=infra/terraform/environments/dev output -raw airflow_instance_id)"
```

For the first deployment, run `gh workflow run publish-airflow.yml --ref main`.
After it succeeds, use Session Manager on EC2 to enable the pipeline once:

```bash
sudo docker exec cdebite-airflow-scheduler-1 airflow dags unpause cdebite_pipeline
```

Airflow catches up missed daily intervals from the configured start date.
Changes to `scripts/pull-release.sh` need a Terraform apply because the SSM
document embeds the script.
Keep the database passwords and Fernet key with the corresponding metadata backup.

Merging an Airflow, dbt or deployment change into main publishes the image
and deploys it to EC2. Keep the local scheduler paused. The instance must be
online and the pipeline idle. Avoid the midnight UTC run.

If deployment fails, check the SSM command ID in GitHub Actions. Once the
issue is resolved, retry the latest main commit with
`gh workflow run publish-airflow.yml --ref main`. A failed health check does
not roll back changes. Revert a bad application commit through a pull request
after checking database migration compatibility.

Check recent runs on EC2.

```bash
sudo docker exec cdebite-airflow-scheduler-1 airflow dags list-runs cdebite_pipeline --limit 3
```

## Source reconciliation

After the latest complete UTC day has loaded, run from the Ubuntu repo root
with the local scheduler configured for the same source and landing database.

```bash
docker compose exec -T -e PYTHONPATH=/opt/airflow/dags airflow-scheduler python - < scripts/check_postgres.py
```

The check scans keys and update timestamps for the four incremental tables.
Missing or stale rows can indicate updates outside the daily lookback.
Absent means a landing key is missing from the current source. Verify source
permissions and confirm deletion with the owner before making any correction.
Unknown means the source watermark is null. This check cannot detect changes
that leave timestamps unchanged. Same-day Sheets corrections arrive with
the next daily snapshot.

## Recovery and costs

Airflow metadata and logs live on one EC2 disk. Before replacing the instance,
pause scheduling, let active tasks finish and take a PostgreSQL backup on EC2.

```bash
umask 077
sudo docker exec cdebite-postgres-1 pg_dump -U postgres -Fc airflow > airflow.dump &&
sudo docker exec -i cdebite-postgres-1 pg_restore -l < airflow.dump > /dev/null
```

Keep a protected copy off the instance and preserve the matching bootstrap keys.
Verify a restore against an isolated database before replacing the host.
The archive listing alone does not prove recovery. Never commit a dump.

Check trial credits and usage in AWS Billing. During breaks, verify the pipeline
is idle and stop the instance from Ubuntu. Scheduled jobs wait until restart.
Storage remains allocated. Run only when downtime is intended.

```bash
aws ec2 stop-instances --instance-ids "$(gh variable get AIRFLOW_INSTANCE_ID)" --region eu-north-1 --profile cdebite-dev
```

Use start-instances with the same arguments to resume. Check container status
and catch-up runs after restart. Monitor disk space with df -h and docker system df.
The release cleanup covers extracted directories only. Docker images remain local.
