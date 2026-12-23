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
