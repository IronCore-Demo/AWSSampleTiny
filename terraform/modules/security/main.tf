locals {
  name_prefix = "${var.project_name}-${var.environment}"
}

data "aws_caller_identity" "current" {}
data "aws_region" "primary" {}
data "aws_region" "secondary" {
  provider = aws.secondary
}

# =============================================================================
# KMS Pair A — Exactly 2 Customer Managed Keys ($2.00/mo total across 2 regions)
#   Key #1 (Secondary Region / us-west-2): SYMMETRIC_DEFAULT (AES-256)
#       Encrypts S3 storage, SQS queues, and EventBridge/CloudFront OAC access.
#   Key #2 (Primary Region / us-east-1): RSA_2048 (ENCRYPT_DECRYPT)
#       Classical asymmetric key — primary ForceGuard PQC upgrade target
#       (RSA_2048 -> ML_KEM_768 / ENCAPSULATE_DECAPSULATE).
# =============================================================================

# KMS Key #1: Symmetric AES-256 CMK (Secondary Region: us-west-2)
resource "aws_kms_key" "symmetric" {
  provider = aws.secondary

  description             = "Symmetric AES-256 CMK for S3 storage and EventBridge/SQS messaging (${data.aws_region.secondary.name})"
  deletion_window_in_days = 7
  enable_key_rotation     = true

  policy = jsonencode({
    Version = "2012-10-17"
    Id      = "forceguard-tiny-symmetric-key-policy"
    Statement = [
      {
        Sid       = "EnableIAMUserPermissions"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid    = "AllowCloudFrontOACRead"
        Effect = "Allow"
        Principal = {
          Service = "cloudfront.amazonaws.com"
        }
        Action = [
          "kms:Decrypt",
          "kms:Encrypt",
          "kms:GenerateDataKey*"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "AWS:SourceAccount" = data.aws_caller_identity.current.account_id
          }
        }
      },
      {
        Sid    = "AllowEventBridgeAndSQS"
        Effect = "Allow"
        Principal = {
          Service = [
            "events.amazonaws.com",
            "sqs.amazonaws.com"
          ]
        }
        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey*"
        ]
        Resource = "*"
      }
    ]
  })

  tags = {
    Name        = "${local.name_prefix}-kms-symmetric-${data.aws_region.secondary.name}"
    Environment = var.environment
    KmsPair     = "PairA-Symmetric"
  }
}

resource "aws_kms_alias" "symmetric" {
  provider = aws.secondary

  name          = "alias/${local.name_prefix}-data"
  target_key_id = aws_kms_key.symmetric.key_id
}

# KMS Key #2: Classical Asymmetric RSA-2048 CMK (Primary Region: us-east-1)
resource "aws_kms_key" "key_exchange" {
  description              = "Classical asymmetric RSA-2048 key for ForceGuard PQC upgrade demo (RSA_2048 -> ML_KEM_768)"
  customer_master_key_spec = "RSA_2048"
  key_usage                = "ENCRYPT_DECRYPT"
  deletion_window_in_days  = 7

  tags = {
    Name        = "${local.name_prefix}-kms-rsa2048-${data.aws_region.primary.name}"
    Environment = var.environment
    KmsPair     = "PairA-Asymmetric-PQC-Target"
  }
}

resource "aws_kms_alias" "key_exchange" {
  name          = "alias/${local.name_prefix}-key-exchange"
  target_key_id = aws_kms_key.key_exchange.key_id
}

# =============================================================================
# EC2 Host Security Group (Primary Region: us-east-1)
# Zero public SSH — managed via AWS Systems Manager (SSM) over outbound TLS 443
# =============================================================================
resource "aws_security_group" "ec2_host" {
  name        = "${local.name_prefix}-ec2-host-sg"
  description = "Zero-public-SSH security group for ForceGuard SSM-managed Ubuntu 22.04 host"
  vpc_id      = var.vpc_id

  ingress {
    description = "Internal VPC HTTPS (443) for Nginx TLS 1.2 / RSA-2048 inspection"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  ingress {
    description = "Internal VPC HTTP (80) for cleartext listener discovery"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  ingress {
    description = "Internal VPC Node.js API backend (3006)"
    from_port   = 3006
    to_port     = 3006
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  ingress {
    description = "Internal VPC OpenSSH (22) only (no public SSH; scanner KEX inspection)"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  ingress {
    description = "Internal VPC ICMP for network discovery"
    from_port   = -1
    to_port     = -1
    protocol    = "icmp"
    cidr_blocks = [var.vpc_cidr]
  }

  egress {
    description = "Outbound internet via IGW for AWS SSM Agent, apt upgrades, and cross-region EventBridge/S3 APIs"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name        = "${local.name_prefix}-ec2-host-sg"
    Environment = var.environment
  }
}

# =============================================================================
# IAM Role & Instance Profile for SSM-Managed EC2 Host
# =============================================================================
resource "aws_iam_role" "ec2_ssm" {
  name = "${local.name_prefix}-ec2-ssm-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
      }
    ]
  })

  tags = {
    Name        = "${local.name_prefix}-ec2-ssm-role"
    Environment = var.environment
  }
}

resource "aws_iam_role_policy_attachment" "ec2_ssm_core" {
  role       = aws_iam_role.ec2_ssm.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "ec2_demo_access" {
  name = "${local.name_prefix}-ec2-demo-policy"
  role = aws_iam_role.ec2_ssm.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "PublishEventsToSecondaryRegionBus"
        Effect   = "Allow"
        Action   = ["events:PutEvents"]
        Resource = "arn:aws:events:${data.aws_region.secondary.name}:${data.aws_caller_identity.current.account_id}:event-bus/${local.name_prefix}-event-bus"
      },
      {
        Sid    = "ReadWriteDemoArtifactsBucket"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:ListBucket"
        ]
        Resource = [
          "arn:aws:s3:::${local.name_prefix}-storage-${data.aws_caller_identity.current.account_id}",
          "arn:aws:s3:::${local.name_prefix}-storage-${data.aws_caller_identity.current.account_id}/artifacts/*"
        ]
      },
      {
        Sid    = "UseDemoKmsKeys"
        Effect = "Allow"
        Action = [
          "kms:Decrypt",
          "kms:Encrypt",
          "kms:GenerateDataKey*",
          "kms:DescribeKey"
        ]
        Resource = [
          aws_kms_key.symmetric.arn,
          aws_kms_key.key_exchange.arn
        ]
      }
    ]
  })
}

resource "aws_iam_instance_profile" "ec2_ssm" {
  name = "${local.name_prefix}-ec2-ssm-profile"
  role = aws_iam_role.ec2_ssm.name

  tags = {
    Name        = "${local.name_prefix}-ec2-ssm-profile"
    Environment = var.environment
  }
}

# =============================================================================
# IAM Role for Serverless Lambda (API Handler + SQS Event Consumer in us-west-2)
# =============================================================================
resource "aws_iam_role" "lambda_exec" {
  name = "${local.name_prefix}-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })

  tags = {
    Name        = "${local.name_prefix}-lambda-role"
    Environment = var.environment
  }
}

resource "aws_iam_role_policy_attachment" "lambda_basic_logs" {
  role       = aws_iam_role.lambda_exec.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "lambda_demo_access" {
  name = "${local.name_prefix}-lambda-demo-policy"
  role = aws_iam_role.lambda_exec.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "S3ArtifactsAccess"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:ListBucket",
          "s3:GetBucketEncryption",
          "s3:GetBucketPolicyStatus"
        ]
        Resource = [
          "arn:aws:s3:::${local.name_prefix}-storage-${data.aws_caller_identity.current.account_id}",
          "arn:aws:s3:::${local.name_prefix}-storage-${data.aws_caller_identity.current.account_id}/artifacts/*"
        ]
      },
      {
        Sid      = "EventBridgePutEvents"
        Effect   = "Allow"
        Action   = ["events:PutEvents"]
        Resource = "arn:aws:events:${data.aws_region.secondary.name}:${data.aws_caller_identity.current.account_id}:event-bus/${local.name_prefix}-event-bus"
      },
      {
        Sid    = "SQSEventSourceConsume"
        Effect = "Allow"
        Action = [
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes",
          "sqs:ChangeMessageVisibility"
        ]
        Resource = "arn:aws:sqs:${data.aws_region.secondary.name}:${data.aws_caller_identity.current.account_id}:${local.name_prefix}-events-queue"
      },
      {
        Sid    = "KmsPairAAccess"
        Effect = "Allow"
        Action = [
          "kms:Decrypt",
          "kms:Encrypt",
          "kms:GenerateDataKey*",
          "kms:DescribeKey",
          "kms:GetKeyRotationStatus"
        ]
        Resource = [
          aws_kms_key.symmetric.arn,
          aws_kms_key.key_exchange.arn
        ]
      }
    ]
  })
}
