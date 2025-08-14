# Output Values

# API Gateway URLs
output "api_gateway_url" {
  description = "API Gateway endpoint URL"
  value       = aws_api_gateway_stage.main.invoke_url
}

output "api_gateway_stage" {
  description = "API Gateway stage name"
  value       = aws_api_gateway_stage.main.stage_name
}

# CloudFront Distribution
output "cloudfront_distribution_id" {
  description = "CloudFront distribution ID"
  value       = aws_cloudfront_distribution.main.id
}

output "cloudfront_domain_name" {
  description = "CloudFront distribution domain name"
  value       = aws_cloudfront_distribution.main.domain_name
}

# S3 Buckets
output "primary_s3_bucket_name" {
  description = "Primary S3 bucket name"
  value       = aws_s3_bucket.primary_images.bucket
}

output "secondary_s3_bucket_name" {
  description = "Secondary S3 bucket name"
  value       = aws_s3_bucket.secondary_images.bucket
}

# Cognito
output "cognito_user_pool_id" {
  description = "Cognito User Pool ID"
  value       = aws_cognito_user_pool.main.id
}

output "cognito_user_pool_client_id" {
  description = "Cognito User Pool Client ID"
  value       = aws_cognito_user_pool_client.main.id
}

output "cognito_identity_pool_id" {
  description = "Cognito Identity Pool ID"
  value       = aws_cognito_identity_pool.main.id
}

output "cognito_domain" {
  description = "Cognito domain for hosted UI"
  value       = aws_cognito_user_pool_domain.main.domain
}

# Lambda Functions
output "api_handler_function_name" {
  description = "API handler Lambda function name"
  value       = aws_lambda_function.api_handler.function_name
}

output "image_processor_function_name" {
  description = "Image processor Lambda function name"
  value       = aws_lambda_function.image_processor.function_name
}

output "edge_auth_function_name" {
  description = "Edge auth Lambda function name"
  value       = aws_lambda_function.edge_auth.function_name
}

# SQS
output "image_processing_queue_url" {
  description = "SQS queue URL for image processing"
  value       = aws_sqs_queue.image_processing.url
}

output "dlq_queue_url" {
  description = "Dead letter queue URL"
  value       = aws_sqs_queue.image_processing_dlq.url
}

# Secrets Manager
output "custom_header_secret_name" {
  description = "Secrets Manager secret name for custom header"
  value       = aws_secretsmanager_secret.custom_header.name
  sensitive   = true
}

output "cloudfront_key_secret_name" {
  description = "Secrets Manager secret name for CloudFront private key"
  value       = aws_secretsmanager_secret.cloudfront_key.name
  sensitive   = true
}

# WAF
output "cloudfront_web_acl_id" {
  description = "CloudFront WAF Web ACL ID"
  value       = aws_wafv2_web_acl.main.id
}

output "api_gateway_web_acl_id" {
  description = "API Gateway WAF Web ACL ID"
  value       = aws_wafv2_web_acl.api_gateway.id
}

# Route53 (if domain is configured)
output "route53_zone_id" {
  description = "Route53 hosted zone ID"
  value       = var.domain_name != "" ? aws_route53_zone.main[0].zone_id : null
}

output "api_domain_name" {
  description = "API custom domain name"
  value       = var.domain_name != "" ? aws_api_gateway_domain_name.primary[0].domain_name : null
}

output "cdn_domain_name" {
  description = "CDN custom domain name"
  value       = var.domain_name != "" ? "cdn.${var.domain_name}" : null
}

# Monitoring
output "cloudwatch_dashboard_url" {
  description = "CloudWatch dashboard URL"
  value       = "https://${data.aws_region.current.name}.console.aws.amazon.com/cloudwatch/home?region=${data.aws_region.current.name}#dashboards:name=${aws_cloudwatch_dashboard.main.dashboard_name}"
}

output "xray_service_map_url" {
  description = "X-Ray service map URL"
  value       = var.enable_xray_tracing ? "https://${data.aws_region.current.name}.console.aws.amazon.com/xray/home?region=${data.aws_region.current.name}#/service-map" : null
}

# SNS Topics
output "alerts_topic_arn" {
  description = "SNS topic ARN for alerts"
  value       = aws_sns_topic.alerts.arn
}

output "notifications_topic_arn" {
  description = "SNS topic ARN for notifications"
  value       = aws_sns_topic.notifications.arn
}

# CloudFront Key Pair
output "cloudfront_public_key_id" {
  description = "CloudFront public key ID for signed URLs"
  value       = aws_cloudfront_public_key.main.id
}

# Environment Information
output "environment" {
  description = "Deployment environment"
  value       = var.environment
}

output "primary_region" {
  description = "Primary AWS region"
  value       = var.primary_region
}

output "secondary_region" {
  description = "Secondary AWS region"
  value       = var.secondary_region
}

# Health Check URLs
output "primary_health_check_url" {
  description = "Primary region health check URL"
  value       = "${aws_api_gateway_stage.main.invoke_url}${var.route53_health_check_path}"
}

# Project Information
output "project_name" {
  description = "Project name"
  value       = local.project_name
}

output "random_suffix" {
  description = "Random suffix used for resource naming"
  value       = random_id.suffix.hex
}

# Deployment Instructions
output "deployment_instructions" {
  description = "Next steps after deployment"
  value = {
    "1_upload_cloudfront_keys" = "Upload your CloudFront private/public key pair to the cloudfront-keys/ directory"
    "2_update_secrets" = "Update the CloudFront private key in Secrets Manager: ${aws_secretsmanager_secret.cloudfront_key.name}"
    "3_configure_oauth" = "Configure Google/Facebook OAuth credentials in Cognito"
    "4_deploy_lambda_code" = "Deploy your Lambda function code to the functions created"
    "5_setup_dns" = var.domain_name != "" ? "Update your domain's nameservers to point to Route53" : "Configure a domain name if needed"
    "6_test_endpoints" = "Test the API endpoints and image upload/download functionality"
  }
}

# Costs Estimation (approximate)
output "estimated_monthly_costs" {
  description = "Estimated monthly costs (USD) - actual costs may vary"
  value = {
    "api_gateway" = "~$3.50 per million requests"
    "lambda" = "~$0.20 per million requests (128MB, 200ms avg)"
    "s3" = "~$0.023 per GB stored + $0.0004 per 1000 requests"
    "cloudfront" = "~$0.085 per GB transferred"
    "cognito" = "Free tier: 50,000 MAUs, then $0.0055 per MAU"
    "secrets_manager" = "~$0.40 per secret per month"
    "cloudwatch" = "~$0.50 per GB ingested"
    "route53" = "~$0.50 per hosted zone + $0.40 per million queries"
    "total_estimated" = "$10-50 per month for moderate usage"
  }
}
