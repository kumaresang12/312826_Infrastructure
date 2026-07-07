# =============================================================================
# SRE Apps - Shared ECS Cluster Infrastructure
# =============================================================================
# Provisions the long-lived shared infrastructure for SRE utility applications:
#   - VPC, subnets, NAT gateway
#   - Application Load Balancer (listeners only — no app-specific rules)
#   - ECS Fargate cluster
#   - KMS key for log encryption
#   - Shared task execution role
#   - GitHub Actions deploy IAM role (see iam-deploy-role/ sub-module)
#
# Application-specific resources (task definitions, services, target groups,
# listener rules, log groups, task IAM roles) are managed by the
# deploy-sre-app GitHub Actions workflow in 312826_DeveloperToolsAutomation.
#
# Cluster metadata (ARNs, IDs) is published to SSM Parameter Store so the
# deploy workflow can discover them without hardcoding.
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
  description = "Environment name (e.g. dev01, engineering)."
  type        = string
}

variable "project_name" {
  description = "Project name prefix used in resource naming."
  type        = string
  default     = "riai"
}

variable "cluster_name" {
  description = "Logical name for this ECS cluster. Defaults to '<project_name>-sre'. Override to avoid collisions with the legacy artifact-registry cluster."
  type        = string
  default     = ""
}

variable "vpc_cidr" {
  description = "CIDR block for the SRE Apps VPC."
  type        = string
  default     = "10.51.0.0/16"
}

variable "log_retention_days" {
  description = "CloudWatch log retention in days (minimum 365 for compliance)."
  type        = number
  default     = 365

  validation {
    condition     = var.log_retention_days >= 365
    error_message = "Log retention must be at least 365 days for compliance."
  }
}

variable "acm_certificate_arn" {
  description = "ACM certificate ARN for the ALB HTTPS listener."
  type        = string
  default     = "arn:aws:acm:us-east-1:952787156724:certificate/80cc9229-a817-4851-a9ee-4cd4ab104b91"

  validation {
    condition     = var.acm_certificate_arn != ""
    error_message = "An ACM certificate ARN is required."
  }
}

# ---------------------------------------------------------------------------
# OIDC (Keycloak) — mandatory for all apps
# ---------------------------------------------------------------------------

variable "oidc_issuer" {
  description = "Keycloak OIDC issuer URL."
  type        = string
}

variable "oidc_authorization_endpoint" {
  description = "Keycloak authorization endpoint. Defaults to <issuer>/protocol/openid-connect/auth."
  type        = string
  default     = ""
}

variable "oidc_token_endpoint" {
  description = "Keycloak token endpoint. Defaults to <issuer>/protocol/openid-connect/token."
  type        = string
  default     = ""
}

variable "oidc_user_info_endpoint" {
  description = "Keycloak user-info endpoint. Defaults to <issuer>/protocol/openid-connect/userinfo."
  type        = string
  default     = ""
}

variable "oidc_client_id" {
  description = "OIDC client ID registered in Keycloak."
  type        = string
}

variable "oidc_client_secret" {
  description = "OIDC client secret."
  type        = string
  sensitive   = true
}

variable "oidc_scope" {
  description = "OIDC scopes (space-separated)."
  type        = string
  default     = "openid profile email"
}

variable "oidc_session_cookie_name" {
  description = "ALB session cookie name."
  type        = string
  default     = "AWSELBAuthSessionCookie"
}

variable "oidc_session_timeout" {
  description = "OIDC session timeout in seconds."
  type        = number
  default     = 3600
}

variable "tags" {
  description = "Additional tags to merge onto all resources."
  type        = map(string)
  default     = {}
}

variable "github_org" {
  description = "GitHub organisation name used in the OIDC trust policy for github-actions-ecs-deploy."
  type        = string
  default     = "Accenture-NEU"
}

# ---------------------------------------------------------------------------
# DNS
# ---------------------------------------------------------------------------
# Route 53 is managed in the hub account — create the alias record manually
# (or via the hub account's own Terraform) after apply:
#
#   Record:  sre-utilities-new.riai-le.accenture.com  (Type A, alias)
#   Target:  alb_dns_name output  →  alb_zone_id output
# ---------------------------------------------------------------------------

# =============================================================================
# LOCALS
# =============================================================================

locals {
  cluster_name = var.cluster_name != "" ? var.cluster_name : "${var.project_name}-sre"

  common_tags = merge(var.tags, {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "terraform"
    Module      = "sre_apps"
  })

  oidc_authorization_endpoint = var.oidc_authorization_endpoint != "" ? var.oidc_authorization_endpoint : "${var.oidc_issuer}/protocol/openid-connect/auth"
  oidc_token_endpoint         = var.oidc_token_endpoint != "" ? var.oidc_token_endpoint : "${var.oidc_issuer}/protocol/openid-connect/token"
  oidc_user_info_endpoint     = var.oidc_user_info_endpoint != "" ? var.oidc_user_info_endpoint : "${var.oidc_issuer}/protocol/openid-connect/userinfo"

  # SSM parameter prefix — the deploy workflow reads from here
  ssm_prefix = "/sre-apps/${local.cluster_name}"

  # Security response headers — applied to both ALB listeners (port 80 + 443)
  # Note: Cache-Control and Referrer-Policy are not supported as native ALB
  # listener attributes; configure those at the nginx/application layer.
  alb_security_headers = {
    strict_transport_security = "max-age=31536000; includeSubDomains; preload"
    x_content_type_options    = "nosniff"
    x_frame_options           = "SAMEORIGIN"
    server_enabled            = false
    content_security_policy   = "default-src 'self' 'unsafe-inline' 'unsafe-eval'; script-src 'self' 'unsafe-inline' 'unsafe-eval' https://js-cdn.dynatrace.com; img-src * data: blob:; font-src * data:; connect-src *; style-src 'self' 'unsafe-inline' https://fonts.googleapis.com; frame-src 'self' blob: https://view.officeapps.live.com https://docs.google.com https://www.youtube.com; worker-src 'self' blob:; frame-ancestors 'self'"
  }
}

# =============================================================================
# DATA SOURCES
# =============================================================================

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

data "aws_availability_zones" "available" {
  state = "available"
}

# =============================================================================
# SSM PARAMETERS — Cluster metadata for the deploy workflow
# =============================================================================

resource "aws_ssm_parameter" "cluster_name" {
  name  = "${local.ssm_prefix}/cluster-name"
  type  = "String"
  value = aws_ecs_cluster.sre_apps.name
  tags  = local.common_tags
}

resource "aws_ssm_parameter" "cluster_arn" {
  name  = "${local.ssm_prefix}/cluster-arn"
  type  = "String"
  value = aws_ecs_cluster.sre_apps.arn
  tags  = local.common_tags
}

resource "aws_ssm_parameter" "alb_https_listener_arn" {
  name  = "${local.ssm_prefix}/alb-https-listener-arn"
  type  = "String"
  value = aws_lb_listener.https.arn
  tags  = local.common_tags
}

resource "aws_ssm_parameter" "alb_security_group_id" {
  name  = "${local.ssm_prefix}/alb-security-group-id"
  type  = "String"
  value = aws_security_group.alb.id
  tags  = local.common_tags
}

resource "aws_ssm_parameter" "vpc_id" {
  name  = "${local.ssm_prefix}/vpc-id"
  type  = "String"
  value = aws_vpc.sre_apps.id
  tags  = local.common_tags
}

resource "aws_ssm_parameter" "private_subnet_ids" {
  name  = "${local.ssm_prefix}/private-subnet-ids"
  type  = "String"
  # Comma-separated — the deploy workflow splits this with --query / sed
  value = join(",", aws_subnet.private[*].id)
  tags  = local.common_tags
}

resource "aws_ssm_parameter" "task_execution_role_arn" {
  name  = "${local.ssm_prefix}/task-execution-role-arn"
  type  = "String"
  value = aws_iam_role.task_execution.arn
  tags  = local.common_tags
}

resource "aws_ssm_parameter" "kms_logs_key_arn" {
  name  = "${local.ssm_prefix}/kms-logs-key-arn"
  type  = "String"
  value = aws_kms_key.logs.arn
  tags  = local.common_tags
}

# OIDC — written once at cluster level; per-app modules read from here.
resource "aws_ssm_parameter" "oidc_issuer" {
  name  = "${local.ssm_prefix}/oidc-issuer"
  type  = "String"
  value = var.oidc_issuer
  tags  = local.common_tags
}

resource "aws_ssm_parameter" "oidc_client_id" {
  name  = "${local.ssm_prefix}/oidc-client-id"
  type  = "String"
  value = var.oidc_client_id
  tags  = local.common_tags
}

resource "aws_ssm_parameter" "oidc_client_secret" {
  name  = "${local.ssm_prefix}/oidc-client-secret"
  type  = "SecureString"
  value = var.oidc_client_secret
  tags  = local.common_tags
}

resource "aws_ssm_parameter" "oidc_authorization_endpoint" {
  name  = "${local.ssm_prefix}/oidc-authorization-endpoint"
  type  = "String"
  value = local.oidc_authorization_endpoint
  tags  = local.common_tags
}

resource "aws_ssm_parameter" "oidc_token_endpoint" {
  name  = "${local.ssm_prefix}/oidc-token-endpoint"
  type  = "String"
  value = local.oidc_token_endpoint
  tags  = local.common_tags
}

resource "aws_ssm_parameter" "oidc_user_info_endpoint" {
  name  = "${local.ssm_prefix}/oidc-user-info-endpoint"
  type  = "String"
  value = local.oidc_user_info_endpoint
  tags  = local.common_tags
}

resource "aws_ssm_parameter" "oidc_scope" {
  name  = "${local.ssm_prefix}/oidc-scope"
  type  = "String"
  value = var.oidc_scope
  tags  = local.common_tags
}

resource "aws_ssm_parameter" "oidc_session_cookie_name" {
  name  = "${local.ssm_prefix}/oidc-session-cookie-name"
  type  = "String"
  value = var.oidc_session_cookie_name
  tags  = local.common_tags
}

resource "aws_ssm_parameter" "oidc_session_timeout" {
  name  = "${local.ssm_prefix}/oidc-session-timeout"
  type  = "String"
  value = tostring(var.oidc_session_timeout)
  tags  = local.common_tags
}

# =============================================================================
# OUTPUTS
# =============================================================================

output "cluster_name" {
  description = "ECS cluster name."
  value       = aws_ecs_cluster.sre_apps.name
}

output "cluster_arn" {
  description = "ECS cluster ARN."
  value       = aws_ecs_cluster.sre_apps.arn
}

output "alb_dns_name" {
  description = "ALB raw AWS DNS name. In the hub DNS account, create a Route 53 alias A record: sre-utilities-new.riai-le.accenture.com -> this value (zone_id: alb_zone_id output)."
  value       = aws_lb.sre_apps.dns_name
}

output "alb_zone_id" {
  description = "ALB hosted zone ID — required alongside alb_dns_name when creating a Route 53 alias record."
  value       = aws_lb.sre_apps.zone_id
}

output "alb_https_listener_arn" {
  description = "ARN of the HTTPS listener (for app listener rules)."
  value       = aws_lb_listener.https.arn
}

output "alb_security_group_id" {
  description = "ALB security group ID (used in task SG ingress rules)."
  value       = aws_security_group.alb.id
}

output "vpc_id" {
  description = "VPC ID."
  value       = aws_vpc.sre_apps.id
}

output "private_subnet_ids" {
  description = "Private subnet IDs for ECS tasks."
  value       = aws_subnet.private[*].id
}

output "task_execution_role_arn" {
  description = "Shared task execution role ARN."
  value       = aws_iam_role.task_execution.arn
}

output "kms_logs_key_arn" {
  description = "KMS key ARN for CloudWatch log encryption."
  value       = aws_kms_key.logs.arn
}

output "ssm_prefix" {
  description = "SSM parameter prefix used by the deploy workflow."
  value       = local.ssm_prefix
}
