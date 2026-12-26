variable "project_name" {
  type        = string
  description = "Project resource naming prefix"
  default     = "forceguard-tiny"
}

variable "environment" {
  type        = string
  description = "Deployment environment"
  default     = "dev"
}

variable "primary_region" {
  type        = string
  description = "Primary AWS region: Host Compute (EC2 t3.micro + VPC), KMS Key #2 (RSA_2048), CloudFront"
  default     = "us-east-1"
}

variable "secondary_region" {
  type        = string
  description = "Secondary AWS region: S3 Storage, EventBridge + SQS Message Bus, Lambda + HTTP API, KMS Key #1 (AES-256)"
  default     = "us-west-2"
}

variable "vpc_cidr" {
  type        = string
  description = "VPC CIDR block in primary region"
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidr" {
  type        = string
  description = "Public subnet CIDR block in primary region"
  default     = "10.0.1.0/24"
}

variable "ec2_instance_type" {
  type        = string
  description = "EC2 instance type for ForceGuard SSM host demo (default: t3.micro)"
  default     = "t3.micro"
}

variable "ec2_root_volume_gb" {
  type        = number
  description = "EBS gp3 root disk size in GB"
  default     = 12
}

variable "lambda_runtime" {
  type        = string
  description = "Lambda Node.js runtime (starts at nodejs20.x for ForceGuard upgrade demo)"
  default     = "nodejs20.x"
}

variable "enforce_s3_tls_policy" {
  type        = bool
  description = "Set false initially so ForceGuard flags & remediates missing aws:SecureTransport Deny policy on S3"
  default     = false
}
