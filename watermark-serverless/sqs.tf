# SQS Configuration

# Main image processing queue
resource "aws_sqs_queue" "image_processing" {
  name                      = "${local.project_name}-image-processing"
  delay_seconds             = 0
  max_message_size          = 262144
  message_retention_seconds = 1209600  # 14 days
  receive_wait_time_seconds = 0
  visibility_timeout_seconds = var.sqs_visibility_timeout

  # Enable encryption
  kms_master_key_id = "alias/aws/sqs"
  
  tags = merge(local.common_tags, {
    Name = "Image Processing Queue"
  })
}

# Dead Letter Queue
resource "aws_sqs_queue" "image_processing_dlq" {
  name                      = "${local.project_name}-image-processing-dlq"
  message_retention_seconds = 1209600  # 14 days
  
  # Enable encryption
  kms_master_key_id = "alias/aws/sqs"
  
  tags = merge(local.common_tags, {
    Name = "Image Processing DLQ"
  })
}

# Redrive policy for main queue
resource "aws_sqs_queue_redrive_policy" "image_processing" {
  queue_url = aws_sqs_queue.image_processing.id
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.image_processing_dlq.arn
    maxReceiveCount     = 3
  })
}

# SQS Queue Policy for S3 notifications
resource "aws_sqs_queue_policy" "image_processing_policy" {
  queue_url = aws_sqs_queue.image_processing.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "s3.amazonaws.com"
        }
        Action   = "sqs:SendMessage"
        Resource = aws_sqs_queue.image_processing.arn
        Condition = {
          ArnEquals = {
            "aws:SourceArn" = aws_s3_bucket.primary_images.arn
          }
        }
      }
    ]
  })
}

# CloudWatch Alarm for DLQ messages
resource "aws_cloudwatch_metric_alarm" "dlq_messages" {
  alarm_name          = "${local.project_name}-dlq-messages"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "1"
  metric_name         = "ApproximateNumberOfVisibleMessages"
  namespace           = "AWS/SQS"
  period              = "300"
  statistic           = "Sum"
  threshold           = "0"
  alarm_description   = "This metric monitors messages in DLQ"
  alarm_actions       = [aws_sns_topic.alerts.arn]

  dimensions = {
    QueueName = aws_sqs_queue.image_processing_dlq.name
  }

  tags = local.common_tags
}

# CloudWatch Alarm for queue length (for auto scaling)
resource "aws_cloudwatch_metric_alarm" "queue_length_high" {
  alarm_name          = "${local.project_name}-queue-length-high"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "ApproximateNumberOfVisibleMessages"
  namespace           = "AWS/SQS"
  period              = "60"
  statistic           = "Average"
  threshold           = "10"
  alarm_description   = "High queue length - scale up Lambda"

  dimensions = {
    QueueName = aws_sqs_queue.image_processing.name
  }

  tags = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "queue_length_low" {
  alarm_name          = "${local.project_name}-queue-length-low"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "ApproximateNumberOfVisibleMessages"
  namespace           = "AWS/SQS"
  period              = "300"
  statistic           = "Average"
  threshold           = "2"
  alarm_description   = "Low queue length - scale down Lambda"

  dimensions = {
    QueueName = aws_sqs_queue.image_processing.name
  }

  tags = local.common_tags
}

# SNS Topic for alerts
resource "aws_sns_topic" "alerts" {
  name = "${local.project_name}-alerts"
  
  tags = local.common_tags
}

# SNS Topic for notifications
resource "aws_sns_topic" "notifications" {
  name = "${local.project_name}-notifications"
  
  tags = local.common_tags
}
