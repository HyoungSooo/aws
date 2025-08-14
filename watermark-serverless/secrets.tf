# Secrets Manager Configuration

# Custom header secret for API protection
resource "aws_secretsmanager_secret" "custom_header" {
  name                    = "${local.project_name}-custom-header-${var.environment}"
  description             = "Custom header value for API protection"
  recovery_window_in_days = 7

  # Auto rotation every 30 days
  rotation_rules {
    automatically_after_days = 30
  }

  tags = merge(local.common_tags, {
    Name = "Custom Header Secret"
  })
}

# Initial custom header value
resource "aws_secretsmanager_secret_version" "custom_header" {
  secret_id = aws_secretsmanager_secret.custom_header.id
  secret_string = jsonencode({
    value = random_password.custom_header.result
  })
}

# Random password for custom header
resource "random_password" "custom_header" {
  length  = 32
  special = true

  keepers = {
    # Change this to force rotation
    version = "1"
  }
}

# CloudFront private key secret
resource "aws_secretsmanager_secret" "cloudfront_key" {
  name                    = "${local.project_name}-cloudfront-key-${var.environment}"
  description             = "CloudFront private key for signed URLs"
  recovery_window_in_days = 7

  tags = merge(local.common_tags, {
    Name = "CloudFront Private Key"
  })
}

# CloudFront private key value (placeholder - must be manually updated)
resource "aws_secretsmanager_secret_version" "cloudfront_key" {
  secret_id = aws_secretsmanager_secret.cloudfront_key.id
  secret_string = jsonencode({
    private_key = "REPLACE_WITH_ACTUAL_PRIVATE_KEY"
    key_pair_id = aws_cloudfront_public_key.main.id
  })

  lifecycle {
    ignore_changes = [secret_string]
  }
}

# Lambda function for secret rotation
resource "aws_lambda_function" "secret_rotation" {
  filename         = "lambda-functions/secret-rotation.zip"
  function_name    = "${local.project_name}-secret-rotation"
  role            = aws_iam_role.secret_rotation.arn
  handler         = "index.lambda_handler"
  runtime         = "python3.11"
  timeout         = 30

  environment {
    variables = {
      SECRET_ARN = aws_secretsmanager_secret.custom_header.arn
    }
  }

  depends_on = [
    aws_iam_role_policy.secret_rotation,
    aws_cloudwatch_log_group.secret_rotation,
    data.archive_file.secret_rotation
  ]

  tags = local.common_tags
}

# Archive secret rotation function
data "archive_file" "secret_rotation" {
  type        = "zip"
  source_dir  = "${path.module}/lambda-functions/secret-rotation"
  output_path = "${path.module}/lambda-functions/secret-rotation.zip"
}

# IAM role for secret rotation Lambda
resource "aws_iam_role" "secret_rotation" {
  name = "${local.project_name}-secret-rotation-role"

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

# IAM policy for secret rotation
resource "aws_iam_role_policy" "secret_rotation" {
  name = "${local.project_name}-secret-rotation-policy"
  role = aws_iam_role.secret_rotation.id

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
          "secretsmanager:GetSecretValue",
          "secretsmanager:PutSecretValue",
          "secretsmanager:UpdateSecretVersionStage"
        ]
        Resource = aws_secretsmanager_secret.custom_header.arn
      }
    ]
  })
}

# CloudWatch Log Group for secret rotation
resource "aws_cloudwatch_log_group" "secret_rotation" {
  name              = "/aws/lambda/${local.project_name}-secret-rotation"
  retention_in_days = 14

  tags = local.common_tags
}

# Lambda permission for Secrets Manager to invoke rotation function
resource "aws_lambda_permission" "secret_rotation" {
  statement_id  = "AllowSecretsManagerInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.secret_rotation.function_name
  principal     = "secretsmanager.amazonaws.com"
}

# Attach rotation function to secret
resource "aws_secretsmanager_secret_rotation" "custom_header" {
  secret_id           = aws_secretsmanager_secret.custom_header.id
  rotation_lambda_arn = aws_lambda_function.secret_rotation.arn

  rotation_rules {
    automatically_after_days = 30
  }

  depends_on = [aws_lambda_permission.secret_rotation]
}

# VPC Endpoint for Secrets Manager (optional for enhanced security)
resource "aws_vpc_endpoint" "secretsmanager" {
  count               = var.enable_vpc_endpoints ? 1 : 0
  vpc_id              = aws_vpc.main[0].id
  service_name        = "com.amazonaws.${data.aws_region.current.name}.secretsmanager"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = aws_subnet.private[*].id
  security_group_ids  = [aws_security_group.vpc_endpoints[0].id]
  
  private_dns_enabled = true

  tags = merge(local.common_tags, {
    Name = "Secrets Manager VPC Endpoint"
  })
}

# Additional variable for VPC endpoints
variable "enable_vpc_endpoints" {
  description = "Enable VPC endpoints for enhanced security"
  type        = bool
  default     = false
}
