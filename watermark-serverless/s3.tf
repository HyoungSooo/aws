# S3 Buckets Configuration

# Primary S3 bucket for images
resource "aws_s3_bucket" "primary_images" {
  bucket = "${local.bucket_name}-primary"
  
  tags = merge(local.common_tags, {
    Name = "Primary Images Bucket"
  })
}

# Secondary S3 bucket for DR
resource "aws_s3_bucket" "secondary_images" {
  provider = aws.secondary
  bucket   = "${local.bucket_name}-secondary"
  
  tags = merge(local.common_tags, {
    Name = "Secondary Images Bucket"
  })
}

# S3 Bucket versioning
resource "aws_s3_bucket_versioning" "primary_versioning" {
  bucket = aws_s3_bucket.primary_images.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_versioning" "secondary_versioning" {
  provider = aws.secondary
  bucket   = aws_s3_bucket.secondary_images.id
  versioning_configuration {
    status = "Enabled"
  }
}

# S3 Bucket encryption
resource "aws_s3_bucket_server_side_encryption_configuration" "primary_encryption" {
  bucket = aws_s3_bucket.primary_images.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "secondary_encryption" {
  provider = aws.secondary
  bucket   = aws_s3_bucket.secondary_images.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# S3 Bucket public access block
resource "aws_s3_bucket_public_access_block" "primary_pab" {
  bucket = aws_s3_bucket.primary_images.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_public_access_block" "secondary_pab" {
  provider = aws.secondary
  bucket   = aws_s3_bucket.secondary_images.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# S3 Lifecycle configuration
resource "aws_s3_bucket_lifecycle_configuration" "primary_lifecycle" {
  bucket = aws_s3_bucket.primary_images.id

  rule {
    id     = "watermark_lifecycle"
    status = "Enabled"

    # Transition to IA after 30 days
    transition {
      days          = var.s3_lifecycle_transition_days
      storage_class = "STANDARD_IA"
    }

    # Transition to Glacier after 90 days
    transition {
      days          = 90
      storage_class = "GLACIER"
    }

    # Delete after 365 days
    expiration {
      days = 365
    }

    # Delete incomplete multipart uploads after 7 days
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

# Cross-Region Replication
resource "aws_s3_bucket_replication_configuration" "primary_replication" {
  role   = aws_iam_role.s3_replication.arn
  bucket = aws_s3_bucket.primary_images.id

  rule {
    id     = "replicate_to_secondary"
    status = "Enabled"

    destination {
      bucket        = aws_s3_bucket.secondary_images.arn
      storage_class = "STANDARD_IA"
    }
  }

  depends_on = [aws_s3_bucket_versioning.primary_versioning]
}

# S3 Event Notification to SQS
resource "aws_s3_bucket_notification" "primary_notification" {
  bucket = aws_s3_bucket.primary_images.id

  queue {
    queue_arn = aws_sqs_queue.image_processing.arn
    events    = ["s3:ObjectCreated:*"]
    
    filter_prefix = "uploads/"
    filter_suffix = ".jpg"
  }

  queue {
    queue_arn = aws_sqs_queue.image_processing.arn
    events    = ["s3:ObjectCreated:*"]
    
    filter_prefix = "uploads/"
    filter_suffix = ".png"
  }

  depends_on = [aws_sqs_queue_policy.image_processing_policy]
}

# IAM role for S3 replication
resource "aws_iam_role" "s3_replication" {
  name = "${local.project_name}-s3-replication-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "s3.amazonaws.com"
        }
      }
    ]
  })

  tags = local.common_tags
}

# IAM policy for S3 replication
resource "aws_iam_role_policy" "s3_replication" {
  name = "${local.project_name}-s3-replication-policy"
  role = aws_iam_role.s3_replication.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:GetObjectVersionForReplication",
          "s3:GetObjectVersionAcl"
        ]
        Resource = "${aws_s3_bucket.primary_images.arn}/*"
      },
      {
        Effect = "Allow"
        Action = [
          "s3:ListBucket"
        ]
        Resource = aws_s3_bucket.primary_images.arn
      },
      {
        Effect = "Allow"
        Action = [
          "s3:ReplicateObject",
          "s3:ReplicateDelete"
        ]
        Resource = "${aws_s3_bucket.secondary_images.arn}/*"
      }
    ]
  })
}
