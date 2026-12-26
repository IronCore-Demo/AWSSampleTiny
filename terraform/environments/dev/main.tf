terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.30"
    }
  }
}

# =============================================================================
# 2-Region AWS Architecture (~$14.22/mo 24/7 | ~$2.98/mo in sleep mode)
#   Region 1 (us-east-1) : Host Compute VPC (no NAT), Ubuntu t3.micro (SSM),
#                          KMS Key #2 (RSA_2048 PQC target), CloudFront Edge
#   Region 2 (us-west-2) : S3 Storage, EventBridge Custom Bus + SQS + DLQ,
#                          Lambda + API Gateway HTTP API, KMS Key #1 (AES-256)
# =============================================================================
provider "aws" {
  region = var.primary_region

  default_tags {
    tags = {
      Project     = var.project_name
      Environment = var.environment
      ManagedBy   = "Terraform"
      RegionRole  = "HostComputeAndEdge"
    }
  }
}

provider "aws" {
  alias  = "us_west_2"
  region = var.secondary_region

  default_tags {
    tags = {
      Project     = var.project_name
      Environment = var.environment
      ManagedBy   = "Terraform"
      RegionRole  = "StorageBusAndServerless"
    }
  }
}

# -----------------------------------------------------------------------------
# [us-east-1] Networking: Single-Subnet VPC + IGW (Zero NAT GW, Zero EIPs)
# -----------------------------------------------------------------------------
module "networking" {
  source = "../../modules/networking"

  project_name       = var.project_name
  environment        = var.environment
  vpc_cidr           = var.vpc_cidr
  public_subnet_cidr = var.public_subnet_cidr
  availability_zone  = "${var.primary_region}a"
}

# -----------------------------------------------------------------------------
# [us-east-1 + us-west-2] Security: KMS Pair A (2 CMKs Only) + IAM + Host SG
# -----------------------------------------------------------------------------
module "security" {
  source = "../../modules/security"
  providers = {
    aws           = aws
    aws.secondary = aws.us_west_2
  }

  project_name = var.project_name
  environment  = var.environment
  vpc_id       = module.networking.vpc_id
  vpc_cidr     = module.networking.vpc_cidr
}

# -----------------------------------------------------------------------------
# [us-west-2] Storage: Single Consolidated S3 Bucket (/web + /artifacts)
# -----------------------------------------------------------------------------
module "storage" {
  source = "../../modules/storage"
  providers = {
    aws = aws.us_west_2
  }

  project_name          = var.project_name
  environment           = var.environment
  kms_symmetric_key_arn = module.security.kms_symmetric_key_arn
}

# -----------------------------------------------------------------------------
# [us-west-2] Message Bus: EventBridge Custom Bus -> SQS Queue + DLQ ($0/mo)
# -----------------------------------------------------------------------------
module "messaging" {
  source = "../../modules/messaging"
  providers = {
    aws = aws.us_west_2
  }

  project_name          = var.project_name
  environment           = var.environment
  kms_symmetric_key_arn = module.security.kms_symmetric_key_arn
}

# -----------------------------------------------------------------------------
# [us-east-1] Host Compute: SSM-Managed Ubuntu 22.04 t3.micro (Sleep/Wake Ready)
# -----------------------------------------------------------------------------
module "compute" {
  source = "../../modules/compute"

  project_name              = var.project_name
  environment               = var.environment
  primary_region            = var.primary_region
  secondary_region          = var.secondary_region
  public_subnet_id          = module.networking.public_subnet_id
  ec2_security_group_id     = module.security.ec2_security_group_id
  ec2_instance_profile_name = module.security.ec2_instance_profile_name
  instance_type             = var.ec2_instance_type
  root_volume_size_gb       = var.ec2_root_volume_gb
  event_bus_name            = module.messaging.event_bus_name
  storage_bucket_name       = module.storage.bucket_name
}

# -----------------------------------------------------------------------------
# [us-west-2] Serverless Compute & Service: Lambda + SQS Trigger + HTTP API
# -----------------------------------------------------------------------------
module "serverless" {
  source = "../../modules/serverless"
  providers = {
    aws = aws.us_west_2
  }

  project_name          = var.project_name
  environment           = var.environment
  primary_region        = var.primary_region
  secondary_region      = var.secondary_region
  lambda_role_arn       = module.security.lambda_role_arn
  lambda_zip_path       = "${path.root}/../../../lambda/lambda.zip"
  lambda_runtime        = var.lambda_runtime
  storage_bucket_name   = module.storage.bucket_name
  event_bus_name        = module.messaging.event_bus_name
  sqs_queue_url         = module.messaging.sqs_queue_url
  sqs_queue_arn         = module.messaging.sqs_queue_arn
  kms_symmetric_key_arn = module.security.kms_symmetric_key_arn
  kms_rsa_key_arn       = module.security.kms_rsa_key_arn
  ec2_instance_id       = module.compute.ec2_instance_id
}

# -----------------------------------------------------------------------------
# [Global / us-east-1] Edge Service: CloudFront CDN -> S3 (/web) + API (/api/*)
# -----------------------------------------------------------------------------
module "frontend" {
  source = "../../modules/frontend"

  project_name                   = var.project_name
  environment                    = var.environment
  s3_bucket_regional_domain_name = module.storage.bucket_regional_domain_name
  api_endpoint                   = module.serverless.api_endpoint
}

# -----------------------------------------------------------------------------
# [us-west-2] S3 Bucket Policy: CloudFront OAC Read on /web/*
# Optional TLS-only Deny rule controlled by var.enforce_s3_tls_policy
# (defaults to false so ForceGuard can detect & remediate it during demos)
# -----------------------------------------------------------------------------
resource "aws_s3_bucket_policy" "storage_policy" {
  provider = aws.us_west_2
  bucket   = module.storage.bucket_id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      [
        {
          Sid       = "AllowCloudFrontOACWebAssets"
          Effect    = "Allow"
          Principal = { Service = "cloudfront.amazonaws.com" }
          Action    = "s3:GetObject"
          Resource  = "${module.storage.bucket_arn}/web/*"
          Condition = {
            StringEquals = {
              "AWS:SourceArn" = module.frontend.cloudfront_distribution_arn
            }
          }
        }
      ],
      var.enforce_s3_tls_policy ? [
        {
          Sid       = "EnforceTLSRequestsOnly"
          Effect    = "Deny"
          Principal = "*"
          Action    = "s3:*"
          Resource = [
            module.storage.bucket_arn,
            "${module.storage.bucket_arn}/*"
          ]
          Condition = {
            Bool = {
              "aws:SecureTransport" = "false"
            }
          }
        }
      ] : []
    )
  })
}
