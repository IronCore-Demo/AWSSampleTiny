locals {
  name_prefix = "${var.project_name}-${var.environment}"
}

data "aws_caller_identity" "current" {}

# =============================================================================
# Single Consolidated Amazon S3 Bucket (Secondary Region: us-west-2)
#   /web/*       -> Static React Dashboard served via CloudFront OAC
#   /artifacts/* -> EventBridge/SQS processed records & firmware demo files
# =============================================================================
resource "aws_s3_bucket" "storage" {
  bucket        = "${local.name_prefix}-storage-${data.aws_caller_identity.current.account_id}"
  force_destroy = var.environment == "dev" ? true : false

  tags = {
    Name        = "${local.name_prefix}-storage"
    Environment = var.environment
    Tier        = "Storage"
  }
}

resource "aws_s3_bucket_versioning" "storage" {
  bucket = aws_s3_bucket.storage.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_public_access_block" "storage" {
  bucket = aws_s3_bucket.storage.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "storage" {
  bucket = aws_s3_bucket.storage.id

  rule {
    apply_server_side_encryption_by_default {
      kms_master_key_id = var.kms_symmetric_key_arn
      sse_algorithm     = "aws:kms"
    }
    bucket_key_enabled = true
  }
}
