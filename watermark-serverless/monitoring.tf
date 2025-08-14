# Monitoring and Observability Configuration

# X-Ray Service Map
resource "aws_xray_sampling_rule" "main" {
  count         = var.enable_xray_tracing ? 1 : 0
  rule_name     = "${local.project_name}-sampling-rule"
  priority      = 9000
  version       = 1
  reservoir_size = 1
  fixed_rate    = 0.1
  url_path      = "*"
  host          = "*"
  http_method   = "*"
  service_type  = "*"
  service_name  = "*"
  resource_arn  = "*"

  tags = local.common_tags
}

# CloudWatch Dashboard
resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = "${local.project_name}-dashboard"

  dashboard_body = jsonencode({
    widgets = [
      {
        type   = "metric"
        x      = 0
        y      = 0
        width  = 12
        height = 6

        properties = {
          metrics = [
            ["AWS/ApiGateway", "Count", "ApiName", aws_api_gateway_rest_api.main.name],
            [".", "Latency", ".", "."],
            [".", "4XXError", ".", "."],
            [".", "5XXError", ".", "."]
          ]
          view    = "timeSeries"
          stacked = false
          region  = data.aws_region.current.name
          title   = "API Gateway Metrics"
          period  = 300
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 6
        width  = 12
        height = 6

        properties = {
          metrics = [
            ["AWS/Lambda", "Duration", "FunctionName", aws_lambda_function.api_handler.function_name],
            [".", "Errors", ".", "."],
            [".", "Invocations", ".", "."],
            [".", "ConcurrentExecutions", ".", "."]
          ]
          view    = "timeSeries"
          stacked = false
          region  = data.aws_region.current.name
          title   = "Lambda Metrics"
          period  = 300
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 12
        width  = 12
        height = 6

        properties = {
          metrics = [
            ["AWS/SQS", "ApproximateNumberOfVisibleMessages", "QueueName", aws_sqs_queue.image_processing.name],
            [".", "NumberOfMessagesSent", ".", "."],
            [".", "NumberOfMessagesReceived", ".", "."],
            [".", "NumberOfMessagesDeleted", ".", "."]
          ]
          view    = "timeSeries"
          stacked = false
          region  = data.aws_region.current.name
          title   = "SQS Metrics"
          period  = 300
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 18
        width  = 12
        height = 6

        properties = {
          metrics = [
            ["AWS/CloudFront", "Requests", "DistributionId", aws_cloudfront_distribution.main.id],
            [".", "BytesDownloaded", ".", "."],
            [".", "4xxErrorRate", ".", "."],
            [".", "5xxErrorRate", ".", "."]
          ]
          view    = "timeSeries"
          stacked = false
          region  = "us-east-1"  # CloudFront metrics are in us-east-1
          title   = "CloudFront Metrics"
          period  = 300
        }
      },
      {
        type   = "log"
        x      = 0
        y      = 24
        width  = 24
        height = 6

        properties = {
          query   = "SOURCE '/aws/lambda/${aws_lambda_function.api_handler.function_name}' | fields @timestamp, @message | sort @timestamp desc | limit 100"
          region  = data.aws_region.current.name
          title   = "Recent Lambda Logs"
          view    = "table"
        }
      }
    ]
  })
}

# Custom CloudWatch Metrics for business logic
resource "aws_cloudwatch_log_metric_filter" "image_uploads" {
  name           = "${local.project_name}-image-uploads"
  log_group_name = aws_cloudwatch_log_group.api_handler.name
  pattern        = "[timestamp, request_id, level=\"INFO\", message=\"Image uploaded successfully\"]"

  metric_transformation {
    name      = "ImageUploads"
    namespace = "Watermark/Application"
    value     = "1"
  }
}

resource "aws_cloudwatch_log_metric_filter" "watermark_processing_time" {
  name           = "${local.project_name}-watermark-processing-time"
  log_group_name = aws_cloudwatch_log_group.image_processor.name
  pattern        = "[timestamp, request_id, level=\"INFO\", message=\"Watermark processing completed\", duration]"

  metric_transformation {
    name      = "WatermarkProcessingTime"
    namespace = "Watermark/Application"
    value     = "$duration"
  }
}

resource "aws_cloudwatch_log_metric_filter" "failed_image_processing" {
  name           = "${local.project_name}-failed-image-processing"
  log_group_name = aws_cloudwatch_log_group.image_processor.name
  pattern        = "[timestamp, request_id, level=\"ERROR\", message=\"Image processing failed\"]"

  metric_transformation {
    name      = "FailedImageProcessing"
    namespace = "Watermark/Application"
    value     = "1"
  }
}

# CloudWatch Alarms for custom metrics
resource "aws_cloudwatch_metric_alarm" "high_image_processing_failures" {
  alarm_name          = "${local.project_name}-high-image-processing-failures"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "FailedImageProcessing"
  namespace           = "Watermark/Application"
  period              = "300"
  statistic           = "Sum"
  threshold           = "5"
  alarm_description   = "High number of image processing failures"
  alarm_actions       = [aws_sns_topic.alerts.arn]

  tags = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "slow_watermark_processing" {
  alarm_name          = "${local.project_name}-slow-watermark-processing"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "WatermarkProcessingTime"
  namespace           = "Watermark/Application"
  period              = "300"
  statistic           = "Average"
  threshold           = "30000"  # 30 seconds
  alarm_description   = "Watermark processing is taking too long"
  alarm_actions       = [aws_sns_topic.alerts.arn]

  tags = local.common_tags
}

# CloudWatch Composite Alarms
resource "aws_cloudwatch_composite_alarm" "application_health" {
  alarm_name        = "${local.project_name}-application-health"
  alarm_description = "Overall application health check"
  alarm_actions     = [aws_sns_topic.alerts.arn]

  alarm_rule = join(" OR ", [
    "ALARM(${aws_cloudwatch_metric_alarm.lambda_errors.alarm_name})",
    "ALARM(${aws_cloudwatch_metric_alarm.lambda_duration.alarm_name})",
    "ALARM(${aws_cloudwatch_metric_alarm.dlq_messages.alarm_name})",
    "ALARM(${aws_cloudwatch_metric_alarm.high_image_processing_failures.alarm_name})",
    "ALARM(${aws_cloudwatch_metric_alarm.cloudfront_5xx_errors.alarm_name})"
  ])

  tags = local.common_tags
}

# CloudWatch Insights Queries
resource "aws_cloudwatch_query_definition" "error_analysis" {
  name = "${local.project_name}/error-analysis"

  log_group_names = [
    aws_cloudwatch_log_group.api_handler.name,
    aws_cloudwatch_log_group.image_processor.name
  ]

  query_string = <<EOF
fields @timestamp, @message
| filter @message like /ERROR/
| sort @timestamp desc
| limit 100
EOF
}

resource "aws_cloudwatch_query_definition" "performance_analysis" {
  name = "${local.project_name}/performance-analysis"

  log_group_names = [
    aws_cloudwatch_log_group.api_handler.name,
    aws_cloudwatch_log_group.image_processor.name
  ]

  query_string = <<EOF
fields @timestamp, @duration
| filter @type = "REPORT"
| stats avg(@duration), max(@duration), min(@duration) by bin(5m)
EOF
}

# SNS Email subscription for alerts (optional)
resource "aws_sns_topic_subscription" "email_alerts" {
  count     = var.alert_email != "" ? 1 : 0
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# Additional variable for email alerts
variable "alert_email" {
  description = "Email address for alerts (leave empty to skip email notifications)"
  type        = string
  default     = ""
  sensitive   = true
}

# Cost monitoring
resource "aws_budgets_budget" "monthly_cost" {
  count        = var.enable_cost_monitoring ? 1 : 0
  name         = "${local.project_name}-monthly-budget"
  budget_type  = "COST"
  limit_amount = var.monthly_budget_limit
  limit_unit   = "USD"
  time_unit    = "MONTHLY"
  time_period_start = "2025-01-01_00:00"

  cost_filters = {
    Tag = ["Project:${local.project_name}"]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                 = 80
    threshold_type            = "PERCENTAGE"
    notification_type         = "ACTUAL"
    subscriber_email_addresses = var.alert_email != "" ? [var.alert_email] : []
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                 = 100
    threshold_type            = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = var.alert_email != "" ? [var.alert_email] : []
  }
}

# Additional variables for cost monitoring
variable "enable_cost_monitoring" {
  description = "Enable cost monitoring with AWS Budgets"
  type        = bool
  default     = true
}

variable "monthly_budget_limit" {
  description = "Monthly budget limit in USD"
  type        = number
  default     = 100
}
