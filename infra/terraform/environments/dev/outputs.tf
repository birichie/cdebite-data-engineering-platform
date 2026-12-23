output "airflow_instance_id" {
  value = aws_instance.airflow.id
}

output "airflow_repository_url" {
  value = aws_ecr_repository.airflow.repository_url
}
