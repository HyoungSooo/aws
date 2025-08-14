# CloudFront Configuration

# CloudFront Origin Access Control (OAC)
resource "aws_cloudfront_origin_access_control" "main" {
  name                              = "${local.project_name}-oac"
  description                       = "OAC for S3 bucket access"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# CloudFront Public Key for signed URLs
resource "aws_cloudfront_public_key" "main" {
  comment     = "${local.project_name} public key"
  encoded_key = file("${path.module}/cloudfront-keys/public_key.pem")
  name        = "${local.project_name}-public-key"
}

# CloudFront Key Group
resource "aws_cloudfront_key_group" "main" {
  name    = "${local.project_name}-key-group"
  comment = "Key group for signed URLs"
  items   = [aws_cloudfront_public_key.main.id]
}

# CloudFront Distribution
resource "aws_cloudfront_distribution" "main" {
  origin {
    domain_name              = aws_s3_bucket.primary_images.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.main.id
    origin_id                = "S3-${aws_s3_bucket.primary_images.bucket}"

    # Custom headers for additional security
    custom_header {
      name  = var.custom_header_name
      value = random_password.custom_header.result
    }
  }

  enabled         = true
  is_ipv6_enabled = true
  comment         = "${local.project_name} CloudFront Distribution"

  # Default cache behavior
  default_cache_behavior {
    allowed_methods  = ["DELETE", "GET", "HEAD", "OPTIONS", "PATCH", "POST", "PUT"]
    cached_methods   = ["GET", "HEAD"]
    target_origin_id = "S3-${aws_s3_bucket.primary_images.bucket}"

    forwarded_values {
      query_string = false
      cookies {
        forward = "none"
      }
    }

    # Lambda@Edge function association
    lambda_function_association {
      event_type   = "viewer-request"
      lambda_arn   = aws_lambda_function.edge_auth.qualified_arn
      include_body = false
    }

    viewer_protocol_policy = "redirect-to-https"
    min_ttl                = 0
    default_ttl            = 3600
    max_ttl                = 86400
    compress               = true

    # Trusted key groups for signed URLs
    trusted_key_groups = [aws_cloudfront_key_group.main.id]
  }

  # Price class
  price_class = var.cloudfront_price_class

  # Geographic restrictions
  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  # SSL certificate
  viewer_certificate {
    cloudfront_default_certificate = true
  }

  # Logging configuration
  logging_config {
    include_cookies = false
    bucket          = aws_s3_bucket.cloudfront_logs.bucket_domain_name
    prefix          = "cloudfront-logs/"
  }

  # Web Application Firewall
  web_acl_id = aws_wafv2_web_acl.main.arn

  tags = local.common_tags
}

# S3 bucket for CloudFront logs
resource "aws_s3_bucket" "cloudfront_logs" {
  bucket = "${local.bucket_name}-cloudfront-logs"

  tags = merge(local.common_tags, {
    Name = "CloudFront Logs Bucket"
  })
}

# S3 bucket lifecycle for CloudFront logs
resource "aws_s3_bucket_lifecycle_configuration" "cloudfront_logs" {
  bucket = aws_s3_bucket.cloudfront_logs.id

  rule {
    id     = "cloudfront_logs_lifecycle"
    status = "Enabled"

    # Delete logs after 90 days
    expiration {
      days = 90
    }

    # Delete incomplete multipart uploads after 7 days
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

# Update S3 bucket policy to allow CloudFront OAC access
resource "aws_s3_bucket_policy" "primary_images" {
  bucket = aws_s3_bucket.primary_images.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowCloudFrontServicePrincipal"
        Effect = "Allow"
        Principal = {
          Service = "cloudfront.amazonaws.com"
        }
        Action   = "s3:GetObject"
        Resource = "${aws_s3_bucket.primary_images.arn}/*"
        Condition = {
          StringEquals = {
            "AWS:SourceArn" = aws_cloudfront_distribution.main.arn
          }
        }
      }
    ]
  })
}

# CloudWatch alarms for CloudFront
resource "aws_cloudwatch_metric_alarm" "cloudfront_4xx_errors" {
  alarm_name          = "${local.project_name}-cloudfront-4xx-errors"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "4xxErrorRate"
  namespace           = "AWS/CloudFront"
  period              = "300"
  statistic           = "Average"
  threshold           = "5"
  alarm_description   = "CloudFront 4xx error rate is high"
  alarm_actions       = [aws_sns_topic.alerts.arn]

  dimensions = {
    DistributionId = aws_cloudfront_distribution.main.id
  }

  tags = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "cloudfront_5xx_errors" {
  alarm_name          = "${local.project_name}-cloudfront-5xx-errors"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "5xxErrorRate"
  namespace           = "AWS/CloudFront"
  period              = "300"
  statistic           = "Average"
  threshold           = "1"
  alarm_description   = "CloudFront 5xx error rate is high"
  alarm_actions       = [aws_sns_topic.alerts.arn]

  dimensions = {
    DistributionId = aws_cloudfront_distribution.main.id
  }

  tags = local.common_tags
}

# Secondary CloudFront Distribution for DR
resource "aws_cloudfront_distribution" "secondary" {
  provider = aws.secondary

  origin {
    domain_name              = aws_s3_bucket.secondary_images.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.secondary.id
    origin_id                = "S3-${aws_s3_bucket.secondary_images.bucket}"

    custom_header {
      name  = var.custom_header_name
      value = random_password.custom_header.result
    }
  }

  enabled         = true
  is_ipv6_enabled = true
  comment         = "${local.project_name} Secondary CloudFront Distribution"

  default_cache_behavior {
    allowed_methods  = ["DELETE", "GET", "HEAD", "OPTIONS", "PATCH", "POST", "PUT"]
    cached_methods   = ["GET", "HEAD"]
    target_origin_id = "S3-${aws_s3_bucket.secondary_images.bucket}"

    forwarded_values {
      query_string = false
      cookies {
        forward = "none"
      }
    }

    viewer_protocol_policy = "redirect-to-https"
    min_ttl                = 0
    default_ttl            = 3600
    max_ttl                = 86400
    compress               = true

    trusted_key_groups = [aws_cloudfront_key_group.secondary.id]
  }

  price_class = var.cloudfront_price_class

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }

  tags = local.common_tags
}

# Secondary region resources
resource "aws_cloudfront_origin_access_control" "secondary" {
  provider                          = aws.secondary
  name                              = "${local.project_name}-oac-secondary"
  description                       = "OAC for secondary S3 bucket access"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_public_key" "secondary" {
  provider    = aws.secondary
  comment     = "${local.project_name} secondary public key"
  encoded_key = file("${path.module}/cloudfront-keys/public_key.pem")
  name        = "${local.project_name}-public-key-secondary"
}

resource "aws_cloudfront_key_group" "secondary" {
  provider = aws.secondary
  name     = "${local.project_name}-key-group-secondary"
  comment  = "Secondary key group for signed URLs"
  items    = [aws_cloudfront_public_key.secondary.id]
}
