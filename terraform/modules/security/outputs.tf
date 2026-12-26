output "kms_symmetric_key_id" {
  value       = aws_kms_key.symmetric.key_id
  description = "KMS Key #1 ID (Symmetric AES-256 in secondary region)"
}

output "kms_symmetric_key_arn" {
  value       = aws_kms_key.symmetric.arn
  description = "KMS Key #1 ARN (Symmetric AES-256 in secondary region)"
}

output "kms_rsa_key_id" {
  value       = aws_kms_key.key_exchange.key_id
  description = "KMS Key #2 ID (Asymmetric RSA-2048 PQC target in primary region)"
}

output "kms_rsa_key_arn" {
  value       = aws_kms_key.key_exchange.arn
  description = "KMS Key #2 ARN (Asymmetric RSA-2048 PQC target in primary region)"
}

output "ec2_security_group_id" {
  value       = aws_security_group.ec2_host.id
  description = "Security Group ID for SSM-managed EC2 host"
}

output "ec2_instance_profile_name" {
  value       = aws_iam_instance_profile.ec2_ssm.name
  description = "IAM Instance Profile name for SSM-managed EC2 host"
}

output "lambda_role_arn" {
  value       = aws_iam_role.lambda_exec.arn
  description = "IAM Role ARN for serverless Lambda function"
}
