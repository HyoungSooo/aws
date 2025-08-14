# Image Watermark Serverless Architecture
# Main Terraform Configuration

terraform {
  required_version = ">= 1.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.1"
    }
  }
}

# Provider Configuration
provider "aws" {
  region = var.primary_region
  
  default_tags {
    tags = {
      Project     = "watermark-serverless"
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}

# Secondary region provider for DR
provider "aws" {
  alias  = "secondary"
  region = var.secondary_region
  
  default_tags {
    tags = {
      Project     = "watermark-serverless"
      Environment = var.environment
      ManagedBy   = "terraform"
      Region      = "secondary"
    }
  }
}

# Data sources
data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

# Random suffix for unique naming
resource "random_id" "suffix" {
  byte_length = 4
}

# Local values
locals {
  project_name = "watermark-serverless"
  bucket_name  = "${local.project_name}-${var.environment}-${random_id.suffix.hex}"
  common_tags = {
    Project     = local.project_name
    Environment = var.environment
  }
}
