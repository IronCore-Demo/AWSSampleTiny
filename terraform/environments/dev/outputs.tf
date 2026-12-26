output "regions" {
  description = "2-Region deployment map"
  value = {
    primary_region   = var.primary_region
    secondary_region = var.secondary_region
  }
}

output "vpc_id" {
  description = "Primary region VPC ID (target for ForceGuard discovery)"
  value       = module.networking.vpc_id
}

output "ec2_instance_id" {
  description = "Primary region SSM-managed EC2 instance ID (used by sleep/wakeup & ForceGuard)"
  value       = module.compute.ec2_instance_id
}

output "ec2_private_ip" {
  description = "EC2 host private IP inside VPC"
  value       = module.compute.ec2_private_ip
}

output "s3_bucket_name" {
  description = "Secondary region S3 storage bucket name (/web and /artifacts)"
  value       = module.storage.bucket_name
}

output "event_bus_name" {
  description = "Secondary region EventBridge custom event bus name"
  value       = module.messaging.event_bus_name
}

output "sqs_queue_url" {
  description = "Secondary region SQS events queue URL"
  value       = module.messaging.sqs_queue_url
}

output "lambda_function_name" {
  description = "Secondary region Lambda function name"
  value       = module.serverless.lambda_function_name
}

output "api_gateway_url" {
  description = "Secondary region API Gateway HTTP API endpoint"
  value       = module.serverless.api_endpoint
}

output "cloudfront_distribution_id" {
  description = "CloudFront distribution ID (for cache invalidation)"
  value       = module.frontend.cloudfront_distribution_id
}

output "cloudfront_url" {
  description = "Public HTTPS URL for Dashboard & API"
  value       = "https://${module.frontend.cloudfront_domain_name}"
}

output "kms_keys" {
  description = "KMS Pair A (2 CMKs across 2 regions)"
  value = {
    symmetric_us_west_2_arn = module.security.kms_symmetric_key_arn
    rsa_2048_us_east_1_arn  = module.security.kms_rsa_key_arn
  }
}
