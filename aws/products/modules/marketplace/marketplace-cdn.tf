# =============================================================================
# CloudFront CDN for Marketplace
# =============================================================================
# Creates a CloudFront distribution fronting the riai-mkp-<env> S3 bucket.
# Used for private content delivery via signed cookies/URLs (key groups).
#
# Components:
#   - Origin Access Control (OAC) for secure S3 access
#   - RSA key pair for signed URLs/cookies (private key stored in SSM)
#   - Key Group referencing the public key
#   - Origin Request Policy (forward Origin, Referer, all cookies/query strings)
#   - Response Headers Policy (RIAI security headers + CORS, NO Cache-Control: no-store)
#   - CloudFront Distribution (HTTPS-only, CachingOptimized, restricted viewer access)
#   - S3 bucket policy allowing CloudFront OAC GetObject
# =============================================================================

# -----------------------------------------------------------------------------
# RSA Key Pair for Signed URLs/Cookies
# -----------------------------------------------------------------------------

resource "tls_private_key" "marketplace_cdn" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

# -----------------------------------------------------------------------------
# CloudFront Public Key
# -----------------------------------------------------------------------------

resource "aws_cloudfront_public_key" "marketplace" {
  name        = "riai-mkp-${var.environment_name}-key"
  comment     = "RSA 2048 public key for marketplace CDN signed URLs/cookies in ${var.environment_name}"
  encoded_key = tls_private_key.marketplace_cdn.public_key_pem
}

# -----------------------------------------------------------------------------
# CloudFront Key Group
# -----------------------------------------------------------------------------

resource "aws_cloudfront_key_group" "marketplace" {
  name    = "riai-mkp-${var.environment_name}-key-group"
  comment = "Key group for marketplace CDN signed cookies/URLs in ${var.environment_name}"
  items   = [aws_cloudfront_public_key.marketplace.id]
}

# -----------------------------------------------------------------------------
# Origin Access Control (OAC)
# -----------------------------------------------------------------------------

resource "aws_cloudfront_origin_access_control" "marketplace" {
  name                              = "riai-mkp-${var.environment_name}-oac"
  description                       = "OAC for riai-mkp-${var.environment_name} S3 bucket"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# -----------------------------------------------------------------------------
# Origin Request Policy
# -----------------------------------------------------------------------------

resource "aws_cloudfront_origin_request_policy" "marketplace" {
  name    = "riai-mkp-${var.environment_name}-origin-policy"
  comment = "Forward origin headers for marketplace CDN in ${var.environment_name}"

  headers_config {
    header_behavior = "whitelist"
    headers {
      items = ["Origin", "Referer"]
    }
  }

  cookies_config {
    cookie_behavior = "all"
  }

  query_strings_config {
    query_string_behavior = "all"
  }
}

# -----------------------------------------------------------------------------
# Response Headers Policy (Security + CORS, no Cache-Control: no-store)
# -----------------------------------------------------------------------------

resource "aws_cloudfront_response_headers_policy" "marketplace" {
  name    = "riai-mkp-${var.environment_name}-response-headers-policy"
  comment = "Security headers for marketplace CDN in ${var.environment_name}"

  cors_config {
    access_control_allow_credentials = true
    origin_override                  = true
    access_control_max_age_sec       = 600

    access_control_allow_headers {
      items = ["Origin", "Content-Type", "Accept"]
    }

    access_control_allow_methods {
      items = ["GET", "HEAD", "OPTIONS"]
    }

    access_control_allow_origins {
      items = [var.environment_base_url]
    }
  }

  security_headers_config {
    strict_transport_security {
      override                   = true
      include_subdomains         = true
      preload                    = true
      access_control_max_age_sec = 31536000
    }

    content_type_options {
      override = true
    }

    frame_options {
      override     = true
      frame_option = "SAMEORIGIN"
    }

    xss_protection {
      override   = true
      protection = true
      mode_block = true
    }

    referrer_policy {
      override        = true
      referrer_policy = "strict-origin-when-cross-origin"
    }

    content_security_policy {
      override                = true
      content_security_policy = "default-src 'self'; img-src * data: blob:; font-src * data:; connect-src *; style-src 'self' 'unsafe-inline'; frame-ancestors 'self'"
    }
  }
}

# -----------------------------------------------------------------------------
# CloudFront Distribution
# -----------------------------------------------------------------------------

resource "aws_cloudfront_distribution" "marketplace" {
  comment         = "riai-mkp-${var.environment_name}-distribution"
  enabled         = true
  is_ipv6_enabled = true
  http_version    = "http2"
  price_class     = "PriceClass_All"

  # Custom domain alias (only when ACM cert is provided)
  aliases = var.marketplace_cdn_acm_certificate_arn != "" ? [local.marketplace_cdn_domain_name] : []

  origin {
    domain_name              = aws_s3_bucket.marketplace.bucket_regional_domain_name
    origin_id                = "riai-mkp-${var.environment_name}-s3"
    origin_access_control_id = aws_cloudfront_origin_access_control.marketplace.id
  }

  default_cache_behavior {
    target_origin_id       = "riai-mkp-${var.environment_name}-s3"
    viewer_protocol_policy = "https-only"
    compress               = true

    allowed_methods = ["GET", "HEAD", "OPTIONS"]
    cached_methods  = ["GET", "HEAD", "OPTIONS"]

    # AWS Managed CachingOptimized policy
    cache_policy_id            = "658327ea-f89d-4fab-a63d-7e88639e58f6"
    origin_request_policy_id   = aws_cloudfront_origin_request_policy.marketplace.id
    response_headers_policy_id = aws_cloudfront_response_headers_policy.marketplace.id

    trusted_key_groups = [aws_cloudfront_key_group.marketplace.id]
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  # Use custom ACM certificate when provided; otherwise fall back to default.
  # TLSv1.2_2021 enforced to remediate TLSv1.0/1.1 and Sweet32 vulnerabilities.
  dynamic "viewer_certificate" {
    for_each = var.marketplace_cdn_acm_certificate_arn != "" ? [1] : []
    content {
      acm_certificate_arn      = var.marketplace_cdn_acm_certificate_arn
      ssl_support_method       = "sni-only"
      minimum_protocol_version = "TLSv1.2_2021"
    }
  }

  dynamic "viewer_certificate" {
    for_each = var.marketplace_cdn_acm_certificate_arn == "" ? [1] : []
    content {
      cloudfront_default_certificate = true
      minimum_protocol_version       = "TLSv1.2_2021"
    }
  }

  tags = merge(local.module_tags, {
    Name = "riai-mkp-${var.environment_name}-distribution"
  })

  lifecycle {
    precondition {
      condition     = var.marketplace_cdn_acm_certificate_arn == "" || var.marketplace_cdn_custom_domain != ""
      error_message = "marketplace_cdn_custom_domain must be set when marketplace_cdn_acm_certificate_arn is provided."
    }
  }
}

# -----------------------------------------------------------------------------
# S3 Bucket Policy: Allow CloudFront OAC GetObject
# -----------------------------------------------------------------------------
# NOTE: This replaces the SSL-only policy in marketplace-s3.tf.
# Both statements are combined here.

resource "aws_s3_bucket_policy" "marketplace" {
  bucket = aws_s3_bucket.marketplace.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowCloudFrontOAC"
        Effect    = "Allow"
        Principal = { Service = "cloudfront.amazonaws.com" }
        Action    = "s3:GetObject"
        Resource  = "${aws_s3_bucket.marketplace.arn}/*"
        Condition = {
          StringEquals = {
            "AWS:SourceArn" = aws_cloudfront_distribution.marketplace.arn
          }
        }
      },
      {
        Sid       = "ForceSSLOnlyAccess"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.marketplace.arn,
          "${aws_s3_bucket.marketplace.arn}/*"
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      }
    ]
  })
}

# -----------------------------------------------------------------------------
# SSM Outputs: CDN references for application consumption
# -----------------------------------------------------------------------------

resource "aws_ssm_parameter" "marketplace_cdn_distribution_id" {
  name        = "${local.ssm_prefix}/marketplace/cdn/distribution_id"
  type        = "String"
  value       = aws_cloudfront_distribution.marketplace.id
  description = "CloudFront distribution ID for marketplace CDN"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "marketplace_cdn_distribution_domain" {
  name        = "${local.ssm_prefix}/marketplace/cdn/distribution_domain"
  type        = "String"
  value       = aws_cloudfront_distribution.marketplace.domain_name
  description = "CloudFront distribution domain for marketplace CDN"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "marketplace_cdn_key_group_id" {
  name        = "${local.ssm_prefix}/marketplace/cdn/key_group_id"
  type        = "String"
  value       = aws_cloudfront_key_group.marketplace.id
  description = "CloudFront key group ID for marketplace CDN signed access"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "marketplace_cdn_public_key_id" {
  name        = "${local.ssm_prefix}/marketplace/cdn/public_key_id"
  type        = "String"
  value       = aws_cloudfront_public_key.marketplace.id
  description = "CloudFront public key ID for marketplace CDN"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "marketplace_cdn_private_key" {
  name        = "${local.ssm_prefix}/marketplace/cdn/private_key"
  type        = "SecureString"
  value       = tls_private_key.marketplace_cdn.private_key_pem
  description = "CloudFront CDN signing private key for marketplace"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "marketplace_cdn_custom_domain" {
  count = var.marketplace_cdn_acm_certificate_arn != "" ? 1 : 0

  name        = "${local.ssm_prefix}/marketplace/cdn/custom_domain"
  type        = "String"
  value       = local.marketplace_cdn_domain_name
  description = "Custom domain name for marketplace CDN (e.g., marketplace-cdn.<env>.<domain>)"

  tags = local.module_tags
}
