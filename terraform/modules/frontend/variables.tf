variable "project_name" {
  type        = string
  description = "Project name prefix"
}

variable "environment" {
  type        = string
  description = "Deployment environment"
}

variable "s3_bucket_regional_domain_name" {
  type        = string
  description = "Regional S3 bucket domain name (secondary region)"
}

variable "api_endpoint" {
  type        = string
  description = "API Gateway HTTP API endpoint URL (secondary region)"
}
