data "aws_caller_identity" "current" {}

data "aws_iam_role" "developer" {
  name = "AccountFullAccessRole"
}

locals {
  raw_prefixes = ["s3", "postgres", "google_sheets"]
}

resource "snowflake_database" "cdebite" {
  name = "CDEBITE_DEV"

  lifecycle {
    prevent_destroy = true
  }
}

resource "snowflake_warehouse" "cdebite" {
  name                = "CDEBITE_DEV_WH"
  warehouse_size      = "XSMALL"
  auto_suspend        = 60
  auto_resume         = "true"
  initially_suspended = true
}

resource "snowflake_schema" "cdebite" {
  for_each = toset(["LANDING", "BRONZE", "SILVER", "GOLD"])

  database = snowflake_database.cdebite.name
  name     = each.value
}

resource "snowflake_account_role" "cdebite" {
  for_each = toset([
    "CDEBITE_LOADER",
    "CDEBITE_TRANSFORMER",
    "CDEBITE_ANALYST"
  ])

  name = each.value
}

resource "snowflake_grant_account_role" "sysadmin" {
  for_each = snowflake_account_role.cdebite

  role_name        = each.value.fully_qualified_name
  parent_role_name = "SYSADMIN"
}

resource "snowflake_grant_privileges_to_account_role" "warehouse_usage" {
  for_each = snowflake_account_role.cdebite

  account_role_name = each.value.fully_qualified_name
  privileges        = ["USAGE"]

  on_account_object {
    object_type = "WAREHOUSE"
    object_name = snowflake_warehouse.cdebite.fully_qualified_name
  }
}

resource "snowflake_grant_privileges_to_account_role" "database_usage" {
  for_each = snowflake_account_role.cdebite

  account_role_name = each.value.fully_qualified_name
  privileges        = ["USAGE"]

  on_account_object {
    object_type = "DATABASE"
    object_name = snowflake_database.cdebite.fully_qualified_name
  }
}

resource "snowflake_grant_privileges_to_account_role" "loader" {
  account_role_name = snowflake_account_role.cdebite["CDEBITE_LOADER"].fully_qualified_name
  privileges        = ["USAGE", "CREATE TABLE"]

  on_schema {
    schema_name = snowflake_schema.cdebite["LANDING"].fully_qualified_name
  }
}

resource "snowflake_grant_privileges_to_account_role" "transformer_landing" {
  account_role_name = snowflake_account_role.cdebite["CDEBITE_TRANSFORMER"].fully_qualified_name
  privileges        = ["USAGE"]

  on_schema {
    schema_name = snowflake_schema.cdebite["LANDING"].fully_qualified_name
  }
}

resource "snowflake_grant_privileges_to_account_role" "transformer" {
  for_each = toset(["BRONZE", "SILVER", "GOLD"])

  account_role_name = snowflake_account_role.cdebite["CDEBITE_TRANSFORMER"].fully_qualified_name
  privileges        = ["USAGE", "CREATE TABLE", "CREATE VIEW"]

  on_schema {
    schema_name = snowflake_schema.cdebite[each.value].fully_qualified_name
  }
}

resource "snowflake_grant_privileges_to_account_role" "analyst" {
  account_role_name = snowflake_account_role.cdebite["CDEBITE_ANALYST"].fully_qualified_name
  privileges        = ["USAGE"]

  on_schema {
    schema_name = snowflake_schema.cdebite["GOLD"].fully_qualified_name
  }
}

resource "snowflake_stage_internal" "raw" {
  name     = "RAW_STAGE"
  database = snowflake_database.cdebite.name
  schema   = snowflake_schema.cdebite["LANDING"].name

  file_format {
    parquet {
      use_logical_type = "true"
    }
  }
}

resource "snowflake_grant_privileges_to_account_role" "loader_stage" {
  account_role_name = snowflake_account_role.cdebite["CDEBITE_LOADER"].fully_qualified_name
  privileges        = ["READ", "WRITE"]

  on_schema_object {
    object_type = "STAGE"
    object_name = snowflake_stage_internal.raw.fully_qualified_name
  }
}

resource "snowflake_service_user" "airflow" {
  name              = "SVC_AIRFLOW"
  default_role      = snowflake_account_role.cdebite["CDEBITE_LOADER"].name
  default_warehouse = snowflake_warehouse.cdebite.name

  rsa_public_key = join("", [
    for line in split("\n", file(pathexpand("~/.snowflake/keys/airflow.pub"))) :
    trimspace(line) if !startswith(line, "-----")
  ])
}

resource "snowflake_grant_account_role" "airflow" {
  role_name = snowflake_account_role.cdebite["CDEBITE_LOADER"].fully_qualified_name
  user_name = snowflake_service_user.airflow.fully_qualified_name
}

resource "snowflake_service_user" "dbt" {
  name              = "SVC_DBT"
  default_role      = snowflake_account_role.cdebite["CDEBITE_TRANSFORMER"].name
  default_warehouse = snowflake_warehouse.cdebite.name

  rsa_public_key = join("", [
    for line in split("\n", file(pathexpand("~/.snowflake/keys/dbt.pub"))) :
    trimspace(line) if !startswith(line, "-----")
  ])
}

resource "snowflake_grant_account_role" "dbt" {
  role_name = snowflake_account_role.cdebite["CDEBITE_TRANSFORMER"].fully_qualified_name
  user_name = snowflake_service_user.dbt.fully_qualified_name
}

resource "aws_s3_bucket" "raw" {
  bucket = "cdebite-dev-raw-${data.aws_caller_identity.current.account_id}"

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_public_access_block" "raw" {
  bucket = aws_s3_bucket.raw.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_iam_role" "ingestion" {
  name = "cdebite-dev-ingestion"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = "sts:AssumeRole"

        Principal = {
          AWS = data.aws_iam_role.developer.arn
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "ingestion" {
  name = "raw-bucket-access"
  role = aws_iam_role.ingestion.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListRawObjects"
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = aws_s3_bucket.raw.arn

        Condition = {
          StringLike = {
            "s3:prefix" = [
              for prefix in local.raw_prefixes : "${prefix}/*"
            ]
          }
        }
      },
      {
        Sid    = "ReadWriteRawObjects"
        Effect = "Allow"
        Action = ["s3:GetObject", "s3:PutObject"]

        Resource = [
          for prefix in local.raw_prefixes :
          "${aws_s3_bucket.raw.arn}/${prefix}/*"
        ]
      }
    ]
  })
}

# Airflow host and default network
variable "airflow_instance_type" {
  type    = string
  default = "m7i-flex.large"
}

data "aws_vpc" "default" {
  default = true
}

data "aws_ec2_instance_type_offerings" "airflow" {
  location_type = "availability-zone"

  filter {
    name   = "instance-type"
    values = [var.airflow_instance_type]
  }
}

data "aws_subnets" "airflow" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }

  filter {
    name   = "default-for-az"
    values = ["true"]
  }

  filter {
    name   = "availability-zone"
    values = data.aws_ec2_instance_type_offerings.airflow.locations
  }
}

data "aws_ssm_parameter" "airflow_ami" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

# Airflow images
resource "aws_ecr_repository" "airflow" {
  name = "cdebite-airflow"

  image_tag_mutability = "IMMUTABLE"
}

resource "aws_ecr_lifecycle_policy" "airflow" {
  repository = aws_ecr_repository.airflow.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep the five most recent release images"
      selection = {
        tagStatus     = "tagged"
        tagPrefixList = ["sha-"]
        countType     = "imageCountMoreThan"
        countNumber   = 5
      }
      action = { type = "expire" }
      }, {
      rulePriority = 2
      description  = "Remove untagged images after one day"
      selection = {
        tagStatus   = "untagged"
        countType   = "sinceImagePushed"
        countUnit   = "days"
        countNumber = 1
      }
      action = { type = "expire" }
    }]
  })
}

# EC2 permissions
resource "aws_iam_role" "airflow_ec2" {
  name = "cdebite-dev-airflow-ec2"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy" "airflow_raw" {
  name   = "raw-bucket-access"
  role   = aws_iam_role.airflow_ec2.name
  policy = aws_iam_role_policy.ingestion.policy
}

resource "aws_iam_role_policy" "airflow_deployment" {
  name = "deployment-access"
  role = aws_iam_role.airflow_ec2.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ssm:UpdateInstanceInformation",
          "ssmmessages:CreateControlChannel",
          "ssmmessages:CreateDataChannel",
          "ssmmessages:OpenControlChannel",
          "ssmmessages:OpenDataChannel"
        ]
        Resource = "*"
      },
      {
        Effect   = "Allow"
        Action   = "ecr:GetAuthorizationToken"
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "ecr:BatchGetImage",
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchCheckLayerAvailability"
        ]
        Resource = aws_ecr_repository.airflow.arn
      },
      {
        Effect = "Allow"
        Action = ["ssm:GetParameter", "ssm:GetParameters"]
        Resource = [
          "arn:aws:ssm:eu-north-1:${data.aws_caller_identity.current.account_id}:parameter/cdebite/local/airflow/bootstrap",
          "arn:aws:ssm:eu-north-1:${data.aws_caller_identity.current.account_id}:parameter/cdebite/deploy/*"
        ]
      }
    ]
  })
}

resource "aws_iam_instance_profile" "airflow" {
  name = "cdebite-dev-airflow"
  role = aws_iam_role.airflow_ec2.name
}

# Session Manager needs no inbound ports.
resource "aws_security_group" "airflow" {
  name        = "cdebite-dev-airflow"
  description = "Airflow accessed through Session Manager"
  vpc_id      = data.aws_vpc.default.id

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_instance" "airflow" {
  ami                         = data.aws_ssm_parameter.airflow_ami.value
  instance_type               = var.airflow_instance_type
  subnet_id                   = sort(tolist(data.aws_subnets.airflow.ids))[0]
  associate_public_ip_address = true
  vpc_security_group_ids      = [aws_security_group.airflow.id]
  iam_instance_profile        = aws_iam_instance_profile.airflow.name

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = 30
    encrypted   = true
  }

  # Review AMI upgrades manually to avoid replacing the local metadata disk.
  lifecycle {
    ignore_changes = [ami]
  }

  user_data = <<-BASH
    #!/bin/bash
    set -euo pipefail
    dnf install -y docker jq
    systemctl enable --now docker
    systemctl enable --now amazon-ssm-agent

    mkdir -p /usr/local/lib/docker/cli-plugins
    cd "$(mktemp -d)"
    url=https://github.com/docker/compose/releases/download/v2.40.3
    file=docker-compose-linux-x86_64
    curl -fsSLO --retry 3 "$url/$file"
    curl -fsSLO --retry 3 "$url/$file.sha256"
    sha256sum -c "$file.sha256"
    install -m 755 "$file" /usr/local/lib/docker/cli-plugins/docker-compose
    docker compose version
    mkdir -p /opt/cdebite
  BASH

  tags = {
    Name = "cdebite-dev-airflow"
  }

  depends_on = [
    aws_iam_role_policy.airflow_raw,
    aws_iam_role_policy.airflow_deployment
  ]
}

output "airflow_instance_id" {
  value = aws_instance.airflow.id
}

output "airflow_repository_url" {
  value = aws_ecr_repository.airflow.repository_url
}

# GitHub Actions can publish images only from this repository's main branch.
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

resource "aws_iam_role" "github_ecr" {
  name = "cdebite-dev-github-ecr"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = aws_iam_openid_connect_provider.github.arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub" = "repo:birichie@44665365/cdebite-data-engineering-platform@1502504234:ref:refs/heads/main"
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "github_ecr" {
  name = "publish-airflow-image"
  role = aws_iam_role.github_ecr.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "ecr:GetAuthorizationToken"
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:BatchGetImage",
          "ecr:CompleteLayerUpload",
          "ecr:DescribeImages",
          "ecr:InitiateLayerUpload",
          "ecr:PutImage",
          "ecr:UploadLayerPart"
        ]
        Resource = aws_ecr_repository.airflow.arn
      }
    ]
  })
}
