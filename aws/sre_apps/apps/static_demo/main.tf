# =============================================================================
# static_demo App Registration — SRE Apps Cluster
# =============================================================================
# Provisions the per-app infrastructure for the RIAI sre-app
# 'static_demo' on the riai-sre ECS cluster.
#
# This must be applied BEFORE the build-static_demo-artifact-registry workflow
# in 312826_DeveloperToolsAutomation is run.  The deploy workflow will fail
# fast if the prerequisite SSM parameters written here are absent.
#
# Backend state key: sre-apps/apps/static_demo/terraform.tfstate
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

variable "oidc_enabled" {
  description = "Enable OIDC/Keycloak authentication on the static_demo listener rule."
  type        = bool
  default     = false
}

variable "oidc_issuer" {
  description = "Keycloak OIDC issuer URL."
  type        = string
  default     = ""
}

variable "oidc_client_id" {
  description = "OIDC client ID for the static_demo Keycloak client."
  type        = string
  default     = ""
}

variable "oidc_client_secret" {
  description = "OIDC client secret for the static_demo Keycloak client."
  type        = string
  default     = ""
  sensitive   = true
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

module "static_demo" {
  source = "../../modules/sre-app"

  cluster_ssm_prefix = "/sre-apps/riai-sre"
  app_name           = "static_demo"
  container_port     = 8501
  path_prefix        = "/static_demo"
  listener_priority  = 10

  # Task IAM role — read access to ECR (execution role handles image pull;
  # add additional managed policies here for S3, Secrets Manager, etc.)
  task_role_managed_policy_arns = []

  # OIDC authentication via Keycloak (optional)
  oidc_enabled       = var.oidc_enabled
  oidc_issuer        = var.oidc_issuer
  oidc_client_id     = var.oidc_client_id
  oidc_client_secret = var.oidc_client_secret

  tags = {
    Environment = var.environment
    Project     = "riai"
    App         = "static_demo"
  }
}

# =============================================================================
# OUTPUTS
# =============================================================================

output "task_role_arn" {
  description = "Task IAM role ARN."
  value       = module.static_demo.task_role_arn
}

output "target_group_arn" {
  description = "ALB target group ARN."
  value       = module.static_demo.target_group_arn
}

output "task_sg_id" {
  description = "Task security group ID."
  value       = module.static_demo.task_sg_id
}

output "listener_rule_arn" {
  description = "ALB listener rule ARN."
  value       = module.static_demo.listener_rule_arn
}

output "ssm_prefix" {
  description = "SSM parameter prefix for deploy workflow consumption."
  value       = module.static_demo.ssm_prefix
}
