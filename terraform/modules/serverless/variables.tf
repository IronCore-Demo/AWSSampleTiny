variable "project_name" {
  type        = string
  description = "Project name prefix"
}

variable "environment" {
  type        = string
  description = "Deployment environment"
}

variable "primary_region" {
  type        = string
  description = "Primary region (EC2 + RSA KMS)"
}

variable "secondary_region" {
  type        = string
  description = "Secondary region (S3 + EventBridge + SQS + Lambda)"
}

variable "lambda_role_arn" {
  type        = string
  description = "IAM Role ARN for Lambda execution"
}

variable "lambda_zip_path" {
  type        = string
  description = "Path to pre-built Lambda deployment zip"
}

variable "lambda_runtime" {
  type        = string
  description = "Lambda Node.js runtime (starts at nodejs20.x for ForceGuard upgrade demo)"
  default     = "nodejs20.x"
}

variable "storage_bucket_name" {
  type        = string
  description = "S3 storage bucket name"
}

variable "event_bus_name" {
  type        = string
  description = "EventBridge custom bus name"
}

variable "sqs_queue_url" {
  type        = string
  description = "SQS events queue URL"
}

variable "sqs_queue_arn" {
  type        = string
  description = "SQS events queue ARN"
}

variable "kms_symmetric_key_arn" {
  type        = string
  description = "KMS Key #1 ARN (Symmetric AES-256 in secondary region)"
}

variable "kms_rsa_key_arn" {
  type        = string
  description = "KMS Key #2 ARN (Asymmetric RSA-2048 in primary region)"
}

variable "ec2_instance_id" {
  type        = string
  description = "Primary region EC2 instance ID (for status display)"
}
