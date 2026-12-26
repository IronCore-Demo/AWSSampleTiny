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
  description = "Primary region where EC2 host runs"
}

variable "secondary_region" {
  type        = string
  description = "Secondary region hosting S3 and EventBridge"
}

variable "public_subnet_id" {
  type        = string
  description = "Public subnet ID (IGW routed)"
}

variable "ec2_security_group_id" {
  type        = string
  description = "EC2 security group ID"
}

variable "ec2_instance_profile_name" {
  type        = string
  description = "SSM IAM instance profile name"
}

variable "instance_type" {
  type        = string
  description = "EC2 instance type (default: t3.micro)"
  default     = "t3.micro"
}

variable "root_volume_size_gb" {
  type        = number
  description = "Root EBS gp3 volume size in GB"
  default     = 12
}

variable "event_bus_name" {
  type        = string
  description = "EventBridge custom bus name in secondary region"
}

variable "storage_bucket_name" {
  type        = string
  description = "S3 storage bucket name in secondary region"
}
