# =============================================================================
# static-site-example App Registration — SRE Apps Cluster
# =============================================================================
# Provisions the per-app infrastructure for the RIAI sre-app
# 'static-site-example' on the riai-sre ECS cluster.
#
# This must be applied BEFORE the build-static-site-example workflow
# in 312826_DeveloperToolsAutomation is run.  The deploy workflow will fail
# fast if the prerequisite SSM parameters written here are absent.
#
# Backend state key: sre-apps/apps/static-site-example/terraform.tfstate
# =============================================================================

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  backend "s3" {}
}

# =============================================================================
# VARIABLES
# =============================================================================

variable "environment" {
  description = "Environment name (e.g. engineering)."
  type        = string
}

# =============================================================================
# PROVIDERS
# =============================================================================

provider "aws" {
  region = "us-east-1"
}

# =============================================================================
# MODULE
# =============================================================================

module "static_site_example" {
  source = "../../modules/sre-app"

  cluster_ssm_prefix = "/sre-apps/riai-sre"
  app_name           = "static-site-example"
  container_port     = 80
  path_prefix        = "/static-site-example"
  listener_priority  = 20

  # Task IAM role — scoped S3 read access for static site content
  task_role_managed_policy_arns = []
  task_role_inline_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "S3StaticSiteRead"
      Effect = "Allow"
      Action = [
        "s3:GetObject",
        "s3:ListBucket"
      ]
      Resource = [
        "arn:aws:s3:::312826-riai-deployment-artifacts",
        "arn:aws:s3:::312826-riai-deployment-artifacts/static-site-example/*"
      ]
    }]
  })

  tags = {
    Environment = var.environment
    Project     = "riai"
    App         = "static-site-example"
  }
}

# =============================================================================
# OUTPUTS
# =============================================================================

output "task_role_arn" {
  description = "Task IAM role ARN."
  value       = module.static_site_example.task_role_arn
}

output "target_group_arn" {
  description = "ALB target group ARN."
  value       = module.static_site_example.target_group_arn
}

output "task_sg_id" {
  description = "Task security group ID."
  value       = module.static_site_example.task_sg_id
}

output "listener_rule_arn" {
  description = "ALB listener rule ARN."
  value       = module.static_site_example.listener_rule_arn
}

output "ssm_prefix" {
  description = "SSM parameter prefix for deploy workflow consumption."
  value       = module.static_site_example.ssm_prefix
}
