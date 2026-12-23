data "aws_caller_identity" "current" {}

data "aws_iam_role" "developer" {
  name = "AccountFullAccessRole"
}

locals {
  raw_prefixes = ["s3", "postgres", "google_sheets"]
}
