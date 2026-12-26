variable "project_name" {
  type        = string
  description = "Project name prefix"
}

variable "environment" {
  type        = string
  description = "Deployment environment"
}

variable "kms_symmetric_key_arn" {
  type        = string
  description = "Symmetric AES-256 KMS Key ARN in the messaging region"
}
