# Lambda Functions Configuration

# Lambda execution role
resource "aws_iam_role" "lambda_execution" {
  name = "${local.project_name}-lambda-execution-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })

  tags = local.common_tags
}

# Lambda execution policy
resource "aws_iam_role_policy" "lambda_execution" {
  name = "${local.project_name}-lambda-execution-policy"
  role = aws_iam_role.lambda_execution.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:*:*:*"
      },
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:ListBucket"
        ]
        Resource = [
          aws_s3_bucket.primary_images.arn,
          "${aws_s3_bucket.primary_images.arn}/*"
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes",
          "sqs:SendMessage"
        ]
        Resource = [
          aws_sqs_queue.image_processing.arn,
          aws_sqs_queue.image_processing_dlq.arn
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue"
        ]
        Resource = [
          aws_secretsmanager_secret.custom_header.arn,
          aws_secretsmanager_secret.cloudfront_key.arn
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "sns:Publish"
        ]
        Resource = [
          aws_sns_topic.notifications.arn
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "xray:PutTraceSegments",
          "xray:PutTelemetryRecords"
        ]
        Resource = "*"
      }
    ]
  })
}

# Lambda Layer for common dependencies
resource "aws_lambda_layer_version" "common_layer" {
  filename            = "lambda-layers/common-layer.zip"
  layer_name          = "${local.project_name}-common-layer"
  compatible_runtimes = ["python3.9", "python3.10", "python3.11"]
  description         = "Common dependencies for watermark functions"

  depends_on = [data.archive_file.common_layer]
}

# Archive common layer
data "archive_file" "common_layer" {
  type        = "zip"
  source_dir  = "${path.module}/lambda-layers/common"
  output_path = "${path.module}/lambda-layers/common-layer.zip"
}

# API Handler Lambda
resource "aws_lambda_function" "api_handler" {
  filename         = "lambda-functions/api-handler.zip"
  function_name    = "${local.project_name}-api-handler"
  role            = aws_iam_role.lambda_execution.arn
  handler         = "index.lambda_handler"
  runtime         = "python3.11"
  timeout         = var.lambda_timeout
  memory_size     = 512

  layers = [aws_lambda_layer_version.common_layer.arn]

  environment {
    variables = {
      BUCKET_NAME           = aws_s3_bucket.primary_images.bucket
      COGNITO_USER_POOL_ID  = aws_cognito_user_pool.main.id
      COGNITO_CLIENT_ID     = aws_cognito_user_pool_client.main.id
      CUSTOM_HEADER_SECRET  = aws_secretsmanager_secret.custom_header.name
      CLOUDFRONT_KEY_SECRET = aws_secretsmanager_secret.cloudfront_key.name
      CLOUDFRONT_DOMAIN     = aws_cloudfront_distribution.main.domain_name
      SQS_QUEUE_URL         = aws_sqs_queue.image_processing.url
      SNS_TOPIC_ARN         = aws_sns_topic.notifications.arn
    }
  }

  tracing_config {
    mode = var.enable_xray_tracing ? "Active" : "PassThrough"
  }

  depends_on = [
    aws_iam_role_policy.lambda_execution,
    aws_cloudwatch_log_group.api_handler,
    data.archive_file.api_handler
  ]

  tags = local.common_tags
}

# Archive API handler
data "archive_file" "api_handler" {
  type        = "zip"
  source_dir  = "${path.module}/lambda-functions/api-handler"
  output_path = "${path.module}/lambda-functions/api-handler.zip"
}

# Image Processing Lambda
resource "aws_lambda_function" "image_processor" {
  filename         = "lambda-functions/image-processor.zip"
  function_name    = "${local.project_name}-image-processor"
  role            = aws_iam_role.lambda_execution.arn
  handler         = "index.lambda_handler"
  runtime         = "python3.11"
  timeout         = 300  # 5 minutes for image processing
  memory_size     = 1024

  layers = [aws_lambda_layer_version.common_layer.arn]

  environment {
    variables = {
      BUCKET_NAME   = aws_s3_bucket.primary_images.bucket
      SNS_TOPIC_ARN = aws_sns_topic.notifications.arn
    }
  }

  tracing_config {
    mode = var.enable_xray_tracing ? "Active" : "PassThrough"
  }

  # Reserved concurrency to control costs
  reserved_concurrent_executions = 10

  depends_on = [
    aws_iam_role_policy.lambda_execution,
    aws_cloudwatch_log_group.image_processor,
    data.archive_file.image_processor
  ]

  tags = local.common_tags
}

# Archive image processor
data "archive_file" "image_processor" {
  type        = "zip"
  source_dir  = "${path.module}/lambda-functions/image-processor"
  output_path = "${path.module}/lambda-functions/image-processor.zip"
}

# Lambda@Edge function for CloudFront
resource "aws_lambda_function" "edge_auth" {
  provider         = aws.us-east-1  # Lambda@Edge must be in us-east-1
  filename         = "lambda-functions/edge-auth.zip"
  function_name    = "${local.project_name}-edge-auth"
  role            = aws_iam_role.lambda_edge_execution.arn
  handler         = "index.handler"
  runtime         = "nodejs18.x"
  timeout         = 5  # Maximum for viewer request
  memory_size     = 128
  publish         = true  # Required for Lambda@Edge

  depends_on = [
    aws_iam_role_policy.lambda_edge_execution,
    aws_cloudwatch_log_group.edge_auth,
    data.archive_file.edge_auth
  ]

  tags = local.common_tags
}

# Archive edge auth
data "archive_file" "edge_auth" {
  type        = "zip"
  source_dir  = "${path.module}/lambda-functions/edge-auth"
  output_path = "${path.module}/lambda-functions/edge-auth.zip"
}

# Lambda@Edge execution role (must be in us-east-1)
resource "aws_iam_role" "lambda_edge_execution" {
  provider = aws.us-east-1
  name     = "${local.project_name}-lambda-edge-execution-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = [
            "lambda.amazonaws.com",
            "edgelambda.amazonaws.com"
          ]
        }
      }
    ]
  })

  tags = local.common_tags
}

# Lambda@Edge execution policy
resource "aws_iam_role_policy" "lambda_edge_execution" {
  provider = aws.us-east-1
  name     = "${local.project_name}-lambda-edge-execution-policy"
  role     = aws_iam_role.lambda_edge_execution.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:*:*:*"
      }
    ]
  })
}

# SQS Event Source Mapping for Image Processor
resource "aws_lambda_event_source_mapping" "sqs_trigger" {
  event_source_arn = aws_sqs_queue.image_processing.arn
  function_name    = aws_lambda_function.image_processor.arn
  batch_size       = 1
  
  # Scaling configuration
  scaling_config {
    maximum_concurrency = 10
  }
}

# CloudWatch Log Groups
resource "aws_cloudwatch_log_group" "api_handler" {
  name              = "/aws/lambda/${local.project_name}-api-handler"
  retention_in_days = 14

  tags = local.common_tags
}

resource "aws_cloudwatch_log_group" "image_processor" {
  name              = "/aws/lambda/${local.project_name}-image-processor"
  retention_in_days = 14

  tags = local.common_tags
}

resource "aws_cloudwatch_log_group" "edge_auth" {
  provider          = aws.us-east-1
  name              = "/aws/lambda/us-east-1.${local.project_name}-edge-auth"
  retention_in_days = 14

  tags = local.common_tags
}

# Lambda Alarms
resource "aws_cloudwatch_metric_alarm" "lambda_errors" {
  alarm_name          = "${local.project_name}-lambda-errors"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "Errors"
  namespace           = "AWS/Lambda"
  period              = "300"
  statistic           = "Sum"
  threshold           = "5"
  alarm_description   = "Lambda function errors"
  alarm_actions       = [aws_sns_topic.alerts.arn]

  dimensions = {
    FunctionName = aws_lambda_function.api_handler.function_name
  }

  tags = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "lambda_duration" {
  alarm_name          = "${local.project_name}-lambda-duration"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "Duration"
  namespace           = "AWS/Lambda"
  period              = "300"
  statistic           = "Average"
  threshold           = "25000"  # 25 seconds
  alarm_description   = "Lambda function high duration"
  alarm_actions       = [aws_sns_topic.alerts.arn]

  dimensions = {
    FunctionName = aws_lambda_function.image_processor.function_name
  }

  tags = local.common_tags
}
