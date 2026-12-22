data "aws_caller_identity" "current" {}

data "aws_iam_role" "developer" {
  name = "AccountFullAccessRole"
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
            "s3:prefix" = ["s3/*", "postgres/*", "google_sheets/*"]
          }
        }
      },
      {
        Sid    = "ReadWriteRawObjects"
        Effect = "Allow"
        Action = ["s3:GetObject", "s3:PutObject"]

        Resource = [
          "${aws_s3_bucket.raw.arn}/s3/*",
          "${aws_s3_bucket.raw.arn}/google_sheets/*",
          "${aws_s3_bucket.raw.arn}/postgres/*"
        ]
      }
    ]
  })
}