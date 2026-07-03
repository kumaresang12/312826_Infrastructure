# =============================================================================
# SRE App Registration Module
# =============================================================================
# Per-application infrastructure that MUST exist before an application can be
# deployed.  Manages resources that are security-sensitive and must not be
# created ad-hoc by deploy pipelines:
#
#   - Task IAM role  (permissions controlled here, not in the deploy pipeline
#                     — prevents escalation to admin roles)
#   - Task security group  (ALB → container ingress only)
#   - ALB target group     (health check + sticky sessions)
#   - ALB listener rule    (path-pattern routing, optional OIDC authentication
#                           — Keycloak client secret never touches the deploy
#                           pipeline, it is managed here as a sensitive var)
#
# Cluster-level resources (VPC, ALB, ECS cluster) are read from SSM so this
# module has no direct dependency on the cluster Terraform state file.
#
# Outputs are written back to SSM.  The deploy-sre-app workflow reads them
# and fails fast if they are absent, enforcing the prerequisite that this
# module has been applied first.
#
# SSM output paths (all under {cluster_ssm_prefix}/apps/{app_name}/):
#   .../target-group-arn
#   .../task-role-arn
#   .../task-sg-id
# =============================================================================

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# =============================================================================
# VARIABLES
# =============================================================================

variable "cluster_ssm_prefix" {
  description = "SSM parameter prefix for the cluster (e.g. /sre-apps/riai-sre)."
  type        = string
  default     = "/sre-apps/riai-sre"
}

variable "app_name" {
  description = "Short application name used in all resource names (e.g. dashboard)."
  type        = string
}

variable "container_port" {
  description = "Port the container listens on."
  type        = number
  default     = 8501
}

variable "path_prefix" {
  description = "URL path prefix for ALB routing (e.g. /dashboard). Must start with /."
  type        = string
}

variable "health_check_path" {
  description = "ALB target group health check path. Defaults to <path_prefix>/_stcore/health."
  type        = string
  default     = ""
}

variable "listener_priority" {
  description = "ALB listener rule priority (lower = higher priority, must be unique per listener)."
  type        = number
}

# ---------------------------------------------------------------------------
# Task IAM role permissions
# ---------------------------------------------------------------------------

variable "task_role_managed_policy_arns" {
  description = "List of managed IAM policy ARNs to attach to the task role."
  type        = list(string)
  default     = []
}

variable "task_role_inline_policy" {
  description = "Inline IAM policy document (JSON) to attach to the task role. Changes require a PR, which is the intended control gate."
  type        = string
  default     = ""
  sensitive   = true
}

# ---------------------------------------------------------------------------
# ALB target group
# ---------------------------------------------------------------------------

variable "sticky_sessions_enabled" {
  description = "Enable sticky sessions (required for Streamlit websockets)."
  type        = bool
  default     = true
}

variable "sticky_sessions_duration_seconds" {
  description = "Sticky session duration in seconds."
  type        = number
  default     = 86400
}

# ---------------------------------------------------------------------------
# OIDC (per-app ALB authentication via Keycloak — optional)
# ---------------------------------------------------------------------------

variable "oidc_enabled" {
  description = "Enable OIDC authentication on the ALB listener rule for this app."
  type        = bool
  default     = false
}

variable "oidc_issuer" {
  description = "Keycloak OIDC issuer URL."
  type        = string
  default     = ""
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
  default     = ""
}

variable "oidc_client_secret" {
  description = "OIDC client secret. Sensitive — never logged or stored in plaintext state."
  type        = string
  default     = ""
  sensitive   = true
}

variable "oidc_scope" {
  description = "OIDC scopes (space-separated)."
  type        = string
  default     = "openid profile email"
}

variable "oidc_session_cookie_name" {
  description = "ALB OIDC session cookie name."
  type        = string
  default     = "AWSELBAuthSessionCookie"
}

variable "oidc_session_timeout" {
  description = "OIDC session timeout in seconds."
  type        = number
  default     = 3600
}

variable "tags" {
  description = "Additional tags to apply to all resources."
  type        = map(string)
  default     = {}
}

# =============================================================================
# LOCALS
# =============================================================================

locals {
  cluster_name = data.aws_ssm_parameter.cluster_name.value
  prefix       = "${local.cluster_name}-${var.app_name}"
  ssm_prefix   = "${var.cluster_ssm_prefix}/apps/${var.app_name}"

  # Health check path: caller-supplied, or derived from path_prefix
  health_check_path = var.health_check_path != "" ? var.health_check_path : "${var.path_prefix}/_stcore/health"

  # OIDC is only active when all required values are present
  oidc_enabled                = var.oidc_enabled && var.oidc_issuer != "" && var.oidc_client_id != "" && var.oidc_client_secret != ""
  oidc_authorization_endpoint = var.oidc_authorization_endpoint != "" ? var.oidc_authorization_endpoint : "${var.oidc_issuer}/protocol/openid-connect/auth"
  oidc_token_endpoint         = var.oidc_token_endpoint != "" ? var.oidc_token_endpoint : "${var.oidc_issuer}/protocol/openid-connect/token"
  oidc_user_info_endpoint     = var.oidc_user_info_endpoint != "" ? var.oidc_user_info_endpoint : "${var.oidc_issuer}/protocol/openid-connect/userinfo"

  common_tags = merge(var.tags, {
    ManagedBy = "terraform"
    App       = var.app_name
    Module    = "sre-app"
  })
}

# =============================================================================
# DATA — cluster metadata from SSM
# =============================================================================

data "aws_ssm_parameter" "cluster_name" {
  name = "${var.cluster_ssm_prefix}/cluster-name"
}

data "aws_ssm_parameter" "alb_https_listener_arn" {
  name = "${var.cluster_ssm_prefix}/alb-https-listener-arn"
}

data "aws_ssm_parameter" "alb_sg_id" {
  name = "${var.cluster_ssm_prefix}/alb-security-group-id"
}

data "aws_ssm_parameter" "vpc_id" {
  name = "${var.cluster_ssm_prefix}/vpc-id"
}

# =============================================================================
# TASK IAM ROLE
# Permissions are defined here (code-reviewed) — the deploy pipeline cannot
# modify or escalate them.
# =============================================================================

resource "aws_iam_role" "task" {
  name = "${local.prefix}-task"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = local.common_tags
}

resource "aws_iam_role_policy_attachment" "task" {
  for_each   = toset(var.task_role_managed_policy_arns)
  role       = aws_iam_role.task.name
  policy_arn = each.value
}

resource "aws_iam_role_policy" "task_inline" {
  count  = var.task_role_inline_policy != "" ? 1 : 0
  name   = "app-permissions"
  role   = aws_iam_role.task.id
  policy = var.task_role_inline_policy
}

# =============================================================================
# TASK SECURITY GROUP
# Only allows ingress from the ALB security group on the container port.
# =============================================================================

resource "aws_security_group" "task" {
  name        = "${local.prefix}-tasks-sg"
  description = "Ingress for ${var.app_name} ECS tasks (from ALB only)"
  vpc_id      = data.aws_ssm_parameter.vpc_id.value

  ingress {
    description     = "Container port from ALB"
    from_port       = var.container_port
    to_port         = var.container_port
    protocol        = "tcp"
    security_groups = [data.aws_ssm_parameter.alb_sg_id.value]
  }

  egress {
    description = "HTTPS to AWS services (ECR, S3, CloudWatch)"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.common_tags, { Name = "${local.prefix}-tasks-sg" })
}

# =============================================================================
# ALB TARGET GROUP
# =============================================================================

resource "aws_lb_target_group" "app" {
  name        = local.prefix
  port        = var.container_port
  protocol    = "HTTP"
  vpc_id      = data.aws_ssm_parameter.vpc_id.value
  target_type = "ip"

  health_check {
    enabled             = true
    path                = local.health_check_path
    protocol            = "HTTP"
    matcher             = "200"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }

  stickiness {
    enabled         = var.sticky_sessions_enabled
    type            = "lb_cookie"
    cookie_duration = var.sticky_sessions_duration_seconds
  }

  tags = local.common_tags

  lifecycle {
    create_before_destroy = true
  }
}

# =============================================================================
# ALB LISTENER RULE
# Path-pattern routing with optional OIDC authentication.
# When oidc_enabled, the authenticate-oidc action runs first (order=1) and
# the Keycloak client secret is managed here — never exposed to the deploy
# pipeline.
# =============================================================================

resource "aws_lb_listener_rule" "app" {
  listener_arn = data.aws_ssm_parameter.alb_https_listener_arn.value
  priority     = var.listener_priority

  condition {
    path_pattern {
      values = [var.path_prefix, "${var.path_prefix}/*"]
    }
  }

  dynamic "action" {
    for_each = local.oidc_enabled ? [1] : []
    content {
      type  = "authenticate-oidc"
      order = 1
      authenticate_oidc {
        issuer                     = var.oidc_issuer
        authorization_endpoint     = local.oidc_authorization_endpoint
        token_endpoint             = local.oidc_token_endpoint
        user_info_endpoint         = local.oidc_user_info_endpoint
        client_id                  = var.oidc_client_id
        client_secret              = var.oidc_client_secret
        scope                      = var.oidc_scope
        session_cookie_name        = var.oidc_session_cookie_name
        session_timeout            = var.oidc_session_timeout
        on_unauthenticated_request = "authenticate"
      }
    }
  }

  action {
    type             = "forward"
    order            = local.oidc_enabled ? 2 : 1
    target_group_arn = aws_lb_target_group.app.arn
  }

  tags = local.common_tags
}

# =============================================================================
# SSM PARAMETERS — published for the deploy workflow to consume
# =============================================================================

resource "aws_ssm_parameter" "target_group_arn" {
  name  = "${local.ssm_prefix}/target-group-arn"
  type  = "String"
  value = aws_lb_target_group.app.arn
  tags  = local.common_tags
}

resource "aws_ssm_parameter" "task_role_arn" {
  name  = "${local.ssm_prefix}/task-role-arn"
  type  = "String"
  value = aws_iam_role.task.arn
  tags  = local.common_tags
}

resource "aws_ssm_parameter" "task_sg_id" {
  name  = "${local.ssm_prefix}/task-sg-id"
  type  = "String"
  value = aws_security_group.task.id
  tags  = local.common_tags
}

# =============================================================================
# OUTPUTS
# =============================================================================

output "task_role_arn" {
  description = "Task IAM role ARN."
  value       = aws_iam_role.task.arn
}

output "task_role_name" {
  description = "Task IAM role name."
  value       = aws_iam_role.task.name
}

output "task_sg_id" {
  description = "Task security group ID."
  value       = aws_security_group.task.id
}

output "target_group_arn" {
  description = "ALB target group ARN."
  value       = aws_lb_target_group.app.arn
}

output "listener_rule_arn" {
  description = "ALB listener rule ARN."
  value       = aws_lb_listener_rule.app.arn
}

output "ssm_prefix" {
  description = "SSM parameter prefix for this app (e.g. /sre-apps/riai-sre/apps/dashboard)."
  value       = local.ssm_prefix
}
