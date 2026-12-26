output "bucket_id" {
  value       = aws_s3_bucket.storage.id
  description = "S3 bucket ID"
}

output "bucket_name" {
  value       = aws_s3_bucket.storage.bucket
  description = "S3 bucket name"
}

output "bucket_arn" {
  value       = aws_s3_bucket.storage.arn
  description = "S3 bucket ARN"
}

output "bucket_regional_domain_name" {
  value       = aws_s3_bucket.storage.bucket_regional_domain_name
  description = "Regional S3 domain name for CloudFront OAC origin"
}
