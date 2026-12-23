# Running Airflow on EC2

## Deploy

Set the instance ID after provisioning or replacing the host. Run from the repository root.

```bash
gh variable set AIRFLOW_INSTANCE_ID --body "$(terraform -chdir=infra/terraform/environments/dev output -raw airflow_instance_id)"
```

EC2 reads its bootstrap credentials from `/cdebite/deploy/bootstrap`.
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
