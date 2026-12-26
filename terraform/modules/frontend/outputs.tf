output "cloudfront_distribution_id" {
  value       = aws_cloudfront_distribution.web_cdn.id
  description = "CloudFront Distribution ID"
}

output "cloudfront_distribution_arn" {
  value       = aws_cloudfront_distribution.web_cdn.arn
  description = "CloudFront Distribution ARN (for S3 OAC bucket policy)"
}

output "cloudfront_domain_name" {
  value       = aws_cloudfront_distribution.web_cdn.domain_name
  description = "CloudFront public HTTPS domain name"
}
