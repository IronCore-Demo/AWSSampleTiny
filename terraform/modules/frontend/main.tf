locals {
  name_prefix   = "${var.project_name}-${var.environment}"
  s3_origin_id  = "${local.name_prefix}-s3-web-origin"
  api_origin_id = "${local.name_prefix}-api-origin"
  api_domain    = replace(var.api_endpoint, "https://", "")
}

# =============================================================================
# CloudFront Origin Access Control (OAC) -> Secondary Region S3 (/web)
# =============================================================================
resource "aws_cloudfront_origin_access_control" "oac" {
  name                              = "${local.name_prefix}-web-oac"
  description                       = "Origin Access Control for ForceGuard Tiny Dashboard"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# =============================================================================
# Amazon CloudFront Distribution (Global Edge CDN — $0.00/mo on Always Free)
#   /*     -> Secondary Region S3 (/web prefix via OAC, KMS Key #1 encrypted)
#   /api/* -> Secondary Region API Gateway HTTP API (Lambda)
# =============================================================================
resource "aws_cloudfront_distribution" "web_cdn" {
  enabled             = true
  is_ipv6_enabled     = true
  default_root_object = "index.html"
  comment             = "ForceGuard Tiny 2-Region Demo Dashboard & API"

  origin {
    domain_name              = var.s3_bucket_regional_domain_name
    origin_id                = local.s3_origin_id
    origin_path              = "/web"
    origin_access_control_id = aws_cloudfront_origin_access_control.oac.id
  }

  origin {
    domain_name = local.api_domain
    origin_id   = local.api_origin_id

    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "https-only"
      origin_ssl_protocols   = ["TLSv1.2"]
    }
  }

  # /api/* -> API Gateway HTTP API (no caching, forward all methods)
  ordered_cache_behavior {
    path_pattern             = "/api/*"
    allowed_methods          = ["DELETE", "GET", "HEAD", "OPTIONS", "PATCH", "POST", "PUT"]
    cached_methods           = ["GET", "HEAD"]
    target_origin_id         = local.api_origin_id
    viewer_protocol_policy   = "redirect-to-https"
    compress                 = true
    cache_policy_id          = "4135ea2d-6df8-44a3-9df3-4b5a84be39ad" # Managed-CachingDisabled
    origin_request_policy_id = "b689b0a8-53d0-40ab-baf2-68738e2966ac" # Managed-AllViewerExceptHostHeader
  }

  # /* -> S3 static React SPA (/web)
  default_cache_behavior {
    allowed_methods        = ["GET", "HEAD", "OPTIONS"]
    cached_methods         = ["GET", "HEAD"]
    target_origin_id       = local.s3_origin_id
    viewer_protocol_policy = "redirect-to-https"
    compress               = true
    cache_policy_id        = "658327ea-f89d-4fab-a63d-7e88639e58f6" # Managed-CachingOptimized
  }

  custom_error_response {
    error_code            = 403
    response_code         = 200
    response_page_path    = "/index.html"
    error_caching_min_ttl = 10
  }

  custom_error_response {
    error_code            = 404
    response_code         = 200
    response_page_path    = "/index.html"
    error_caching_min_ttl = 10
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }

  tags = {
    Name        = "${local.name_prefix}-cdn"
    Environment = var.environment
    Tier        = "EdgeService"
  }
}
