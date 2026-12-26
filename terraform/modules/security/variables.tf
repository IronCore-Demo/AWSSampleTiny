variable "project_name" {
  type        = string
  description = "Project name prefix"
}

variable "environment" {
  type        = string
  description = "Deployment environment"
}

variable "vpc_id" {
  type        = string
  description = "Primary region VPC ID"
}

variable "vpc_cidr" {
  type        = string
  description = "Primary region VPC CIDR block"
}
