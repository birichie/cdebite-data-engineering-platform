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