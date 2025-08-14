# Route 53 Configuration for DR

# Primary hosted zone (if you have a domain)
resource "aws_route53_zone" "main" {
  count = var.domain_name != "" ? 1 : 0
  name  = var.domain_name

  tags = local.common_tags
}

# Health check for primary region
resource "aws_route53_health_check" "primary" {
  count                           = var.domain_name != "" ? 1 : 0
  fqdn                           = aws_api_gateway_domain_name.primary[0].domain_name
  port                           = 443
  type                           = "HTTPS"
  resource_path                  = var.route53_health_check_path
  failure_threshold              = 3
  request_interval               = 30
  cloudwatch_logs_region         = data.aws_region.current.name
  cloudwatch_alarm_region        = data.aws_region.current.name
  insufficient_data_health_status = "Failure"

  tags = merge(local.common_tags, {
    Name = "Primary Region Health Check"
  })
}

# Health check for secondary region
resource "aws_route53_health_check" "secondary" {
  count                           = var.domain_name != "" ? 1 : 0
  fqdn                           = aws_api_gateway_domain_name.secondary[0].domain_name
  port                           = 443
  type                           = "HTTPS"
  resource_path                  = var.route53_health_check_path
  failure_threshold              = 3
  request_interval               = 30
  cloudwatch_logs_region         = var.secondary_region
  cloudwatch_alarm_region        = var.secondary_region
  insufficient_data_health_status = "Failure"

  tags = merge(local.common_tags, {
    Name = "Secondary Region Health Check"
  })
}

# Primary API Gateway domain name
resource "aws_api_gateway_domain_name" "primary" {
  count           = var.domain_name != "" ? 1 : 0
  domain_name     = "api.${var.domain_name}"
  certificate_arn = aws_acm_certificate.primary[0].arn

  endpoint_configuration {
    types = ["REGIONAL"]
  }

  depends_on = [aws_acm_certificate_validation.primary]

  tags = local.common_tags
}

# Secondary API Gateway domain name
resource "aws_api_gateway_domain_name" "secondary" {
  count           = var.domain_name != "" ? 1 : 0
  provider        = aws.secondary
  domain_name     = "api-dr.${var.domain_name}"
  certificate_arn = aws_acm_certificate.secondary[0].arn

  endpoint_configuration {
    types = ["REGIONAL"]
  }

  depends_on = [aws_acm_certificate_validation.secondary]

  tags = local.common_tags
}

# Primary API record with health check
resource "aws_route53_record" "api_primary" {
  count   = var.domain_name != "" ? 1 : 0
  zone_id = aws_route53_zone.main[0].zone_id
  name    = "api"
  type    = "A"

  set_identifier = "primary"
  
  failover_routing_policy {
    type = "PRIMARY"
  }

  health_check_id = aws_route53_health_check.primary[0].id

  alias {
    name                   = aws_api_gateway_domain_name.primary[0].cloudfront_domain_name
    zone_id                = aws_api_gateway_domain_name.primary[0].cloudfront_zone_id
    evaluate_target_health = true
  }
}

# Secondary API record for failover
resource "aws_route53_record" "api_secondary" {
  count   = var.domain_name != "" ? 1 : 0
  zone_id = aws_route53_zone.main[0].zone_id
  name    = "api"
  type    = "A"

  set_identifier = "secondary"
  
  failover_routing_policy {
    type = "SECONDARY"
  }

  alias {
    name                   = aws_api_gateway_domain_name.secondary[0].cloudfront_domain_name
    zone_id                = aws_api_gateway_domain_name.secondary[0].cloudfront_zone_id
    evaluate_target_health = true
  }
}

# CloudFront distribution records
resource "aws_route53_record" "cdn_primary" {
  count   = var.domain_name != "" ? 1 : 0
  zone_id = aws_route53_zone.main[0].zone_id
  name    = "cdn"
  type    = "A"

  set_identifier = "primary"
  
  failover_routing_policy {
    type = "PRIMARY"
  }

  alias {
    name                   = aws_cloudfront_distribution.main.domain_name
    zone_id                = aws_cloudfront_distribution.main.hosted_zone_id
    evaluate_target_health = false
  }
}

resource "aws_route53_record" "cdn_secondary" {
  count   = var.domain_name != "" ? 1 : 0
  zone_id = aws_route53_zone.main[0].zone_id
  name    = "cdn"
  type    = "A"

  set_identifier = "secondary"
  
  failover_routing_policy {
    type = "SECONDARY"
  }

  alias {
    name                   = aws_cloudfront_distribution.secondary.domain_name
    zone_id                = aws_cloudfront_distribution.secondary.hosted_zone_id
    evaluate_target_health = false
  }
}

# SSL Certificates
resource "aws_acm_certificate" "primary" {
  count           = var.domain_name != "" ? 1 : 0
  domain_name     = "api.${var.domain_name}"
  validation_method = "DNS"

  subject_alternative_names = [
    "*.${var.domain_name}"
  ]

  lifecycle {
    create_before_destroy = true
  }

  tags = local.common_tags
}

resource "aws_acm_certificate" "secondary" {
  count           = var.domain_name != "" ? 1 : 0
  provider        = aws.secondary
  domain_name     = "api-dr.${var.domain_name}"
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }

  tags = local.common_tags
}

# Certificate validation
resource "aws_route53_record" "primary_cert_validation" {
  count   = var.domain_name != "" ? 1 : 0
  for_each = {
    for dvo in aws_acm_certificate.primary[0].domain_validation_options : dvo.domain_name => {
      name   = dvo.resource_record_name
      record = dvo.resource_record_value
      type   = dvo.resource_record_type
    }
  }

  allow_overwrite = true
  name            = each.value.name
  records         = [each.value.record]
  ttl             = 60
  type            = each.value.type
  zone_id         = aws_route53_zone.main[0].zone_id
}

resource "aws_route53_record" "secondary_cert_validation" {
  count   = var.domain_name != "" ? 1 : 0
  for_each = {
    for dvo in aws_acm_certificate.secondary[0].domain_validation_options : dvo.domain_name => {
      name   = dvo.resource_record_name
      record = dvo.resource_record_value
      type   = dvo.resource_record_type
    }
  }

  allow_overwrite = true
  name            = each.value.name
  records         = [each.value.record]
  ttl             = 60
  type            = each.value.type
  zone_id         = aws_route53_zone.main[0].zone_id
}

resource "aws_acm_certificate_validation" "primary" {
  count           = var.domain_name != "" ? 1 : 0
  certificate_arn = aws_acm_certificate.primary[0].arn
  validation_record_fqdns = [for record in aws_route53_record.primary_cert_validation[0] : record.fqdn]

  timeouts {
    create = "5m"
  }
}

resource "aws_acm_certificate_validation" "secondary" {
  count           = var.domain_name != "" ? 1 : 0
  provider        = aws.secondary
  certificate_arn = aws_acm_certificate.secondary[0].arn
  validation_record_fqdns = [for record in aws_route53_record.secondary_cert_validation[0] : record.fqdn]

  timeouts {
    create = "5m"
  }
}

# API Gateway base path mapping
resource "aws_api_gateway_base_path_mapping" "primary" {
  count       = var.domain_name != "" ? 1 : 0
  api_id      = aws_api_gateway_rest_api.main.id
  stage_name  = aws_api_gateway_stage.main.stage_name
  domain_name = aws_api_gateway_domain_name.primary[0].domain_name
}

resource "aws_api_gateway_base_path_mapping" "secondary" {
  count       = var.domain_name != "" ? 1 : 0
  provider    = aws.secondary
  api_id      = aws_api_gateway_rest_api.secondary[0].id
  stage_name  = aws_api_gateway_stage.secondary[0].stage_name
  domain_name = aws_api_gateway_domain_name.secondary[0].domain_name
}

# CloudWatch Alarms for Route53 Health Checks
resource "aws_cloudwatch_metric_alarm" "health_check_primary" {
  count               = var.domain_name != "" ? 1 : 0
  alarm_name          = "${local.project_name}-health-check-primary"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "HealthCheckStatus"
  namespace           = "AWS/Route53"
  period              = "60"
  statistic           = "Minimum"
  threshold           = "1"
  alarm_description   = "Primary region health check failed"
  alarm_actions       = [aws_sns_topic.alerts.arn]

  dimensions = {
    HealthCheckId = aws_route53_health_check.primary[0].id
  }

  tags = local.common_tags
}

# Additional variable for domain
variable "domain_name" {
  description = "Domain name for the application (leave empty to skip Route53 setup)"
  type        = string
  default     = ""
}
