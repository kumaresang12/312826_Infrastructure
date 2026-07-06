# =============================================================================
# Canvas Codegen-Apps — ECS Fargate Substrate
# =============================================================================
# Per-environment AWS resources that the codegen-apps pipeline targets when
# deploying user-provided applications generated through Canvas:
#
#   * ECS Fargate cluster shared by every codegen-app in this env
#   * Shared ALB (separate from foundation's EKS ingress ALB) with HTTPS
#     listener; default action is a 404 fixed-response. Per-app listener
#     rules are added later by the codegen-apps pipeline, in an "inactive"
#     state (fixed-response 503) so deployment is decoupled from activation.
#   * One CloudWatch log group; codegen-app tasks write streams prefixed
#     $${user}/$${app}/...
#   * Task-execution role and a shared codegen-apps task role with NO AWS
#     permissions in v1 (D10) — widening this role widens every running
#     codegen-app, by design.
#   * Security groups for the ALB and for tasks.
#   * SSM parameters under /${var.environment_name}/riai/canvas/codegen-apps/...
#     read by the codegen-apps pipeline at deploy time.
#
# Everything is gated by var.enable_codegen_apps so Canvas can be deployed
# to an environment without bringing up the codegen-apps substrate.
#
# The pipeline that uses this substrate (in 312826_ci-cd) is responsible
# for: ECS services, task definitions, ECR repos under userapps/*, per-app
# listener rules + target groups, and per-app SSM secrets under
# /${var.environment_name}/riai/canvas/codegen-apps/userapps/*.
# =============================================================================

# -----------------------------------------------------------------------------
# Locals
# -----------------------------------------------------------------------------
locals {
  codegen_apps_name_prefix = "${var.environment_name}-canvas-codegen-apps"
  codegen_apps_log_group   = "/aws/ecs/${var.environment_name}/canvas-codegen-apps"
  codegen_apps_ssm_prefix  = "${local.ssm_prefix}/canvas/codegen-apps"

  # Per-env base domain for codegen-app host names. Pipelines compose per-app
  # URLs as <app>-<user>.<base-domain>. Override via var.codegen_apps_base_domain;
  # defaults to ${env}.apps.<domain_name>.
  codegen_apps_base_domain = (
    var.codegen_apps_base_domain != ""
    ? var.codegen_apps_base_domain
    : (var.domain_name != "" ? "${var.environment_name}-codegen-apps.${var.domain_name}" : "")
  )

  codegen_apps_tags = merge(var.tags, {
    Application = "canvas"
    Subsystem   = "codegen-apps"
  })
}

# -----------------------------------------------------------------------------
# SSM inputs — discover VPC and subnet IDs published by foundation/network
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "codegen_apps_vpc_id" {
  count = var.enable_codegen_apps ? 1 : 0
  name  = "${local.ssm_prefix}/vpc/id"
}

data "aws_ssm_parameter" "codegen_apps_private_subnet_ids" {
  count = var.enable_codegen_apps ? 1 : 0
  # Private subnets where workloads run. Published by the Network module
  # (same subnets EKS uses for its nodes).
  name = "${local.ssm_prefix}/network/eks_subnet_ids"
}

data "aws_ssm_parameter" "codegen_apps_public_subnet_ids" {
  count = var.enable_codegen_apps ? 1 : 0
  # Public subnets used by the codegen-apps ALB. Same subnets the foundation
  # ALB uses.
  name = "${local.ssm_prefix}/network/gateway_subnet_ids"
}

locals {
  codegen_apps_vpc_id             = try(data.aws_ssm_parameter.codegen_apps_vpc_id[0].value, "")
  codegen_apps_private_subnet_ids = try(split(",", data.aws_ssm_parameter.codegen_apps_private_subnet_ids[0].value), [])
  codegen_apps_public_subnet_ids  = try(split(",", data.aws_ssm_parameter.codegen_apps_public_subnet_ids[0].value), [])
}

# -----------------------------------------------------------------------------
# ECS Cluster + Fargate capacity providers
# -----------------------------------------------------------------------------
resource "aws_ecs_cluster" "codegen_apps" {
  count = var.enable_codegen_apps ? 1 : 0

  name = local.codegen_apps_name_prefix

  setting {
    name  = "containerInsights"
    value = var.codegen_apps_container_insights ? "enabled" : "disabled"
  }

  tags = local.codegen_apps_tags
}

resource "aws_ecs_cluster_capacity_providers" "codegen_apps" {
  count = var.enable_codegen_apps ? 1 : 0

  cluster_name       = aws_ecs_cluster.codegen_apps[0].name
  capacity_providers = var.codegen_apps_enable_fargate_spot ? ["FARGATE", "FARGATE_SPOT"] : ["FARGATE"]

  default_capacity_provider_strategy {
    capacity_provider = "FARGATE"
    weight            = 1
    base              = 1
  }
}

# -----------------------------------------------------------------------------
# CloudWatch Log Group (shared across all codegen-apps in this env)
# -----------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "codegen_apps" {
  count = var.enable_codegen_apps ? 1 : 0

  name              = local.codegen_apps_log_group
  retention_in_days = var.codegen_apps_log_retention_days

  tags = local.codegen_apps_tags
}

# -----------------------------------------------------------------------------
# IAM: ECS Task Execution Role
# Used by the ECS agent to pull images from ECR and write task logs to the
# shared log group. Standard AWS managed policy plus a scoped logs policy.
# -----------------------------------------------------------------------------
resource "aws_iam_role" "codegen_apps_task_execution" {
  count = var.enable_codegen_apps ? 1 : 0

  name = "${local.codegen_apps_name_prefix}-task-exec"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = local.codegen_apps_tags
}

resource "aws_iam_role_policy_attachment" "codegen_apps_task_execution_managed" {
  count = var.enable_codegen_apps ? 1 : 0

  role       = aws_iam_role.codegen_apps_task_execution[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role_policy" "codegen_apps_task_execution_logs" {
  count = var.enable_codegen_apps ? 1 : 0

  name = "logs-write"
  role = aws_iam_role.codegen_apps_task_execution[0].name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "logs:CreateLogStream",
        "logs:PutLogEvents",
      ]
      Resource = "${aws_cloudwatch_log_group.codegen_apps[0].arn}:*"
    }]
  })
}

# -----------------------------------------------------------------------------
# IAM: Shared Codegen-Apps Task Role
# Every codegen-app in this env runs under this single role.
# v1 has NO AWS permissions attached, by design (D10). Adding any permission
# widens every running codegen-app — change deliberately.
# -----------------------------------------------------------------------------
resource "aws_iam_role" "codegen_apps_task" {
  count = var.enable_codegen_apps ? 1 : 0

  name        = "${local.codegen_apps_name_prefix}-task-role"
  description = "Shared task role for every codegen-app in this env. v1: no permissions attached. Adding any permission widens every running codegen-app - change deliberately."

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = local.codegen_apps_tags
}

# -----------------------------------------------------------------------------
# Security Group: codegen-apps ALB (public-facing)
# -----------------------------------------------------------------------------
resource "aws_security_group" "codegen_apps_alb" {
  count = var.enable_codegen_apps ? 1 : 0

  name        = "${local.codegen_apps_name_prefix}-alb-sg"
  description = "Public ingress to the canvas codegen-apps ALB"
  vpc_id      = local.codegen_apps_vpc_id

  tags = local.codegen_apps_tags
}

resource "aws_security_group_rule" "codegen_apps_alb_https_in" {
  count = var.enable_codegen_apps ? 1 : 0

  type              = "ingress"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = var.codegen_apps_alb_ingress_cidr_blocks
  security_group_id = aws_security_group.codegen_apps_alb[0].id
  description       = "Public HTTPS"
}

resource "aws_security_group_rule" "codegen_apps_alb_http_in" {
  count = var.enable_codegen_apps ? 1 : 0

  type              = "ingress"
  from_port         = 80
  to_port           = 80
  protocol          = "tcp"
  cidr_blocks       = var.codegen_apps_alb_ingress_cidr_blocks
  security_group_id = aws_security_group.codegen_apps_alb[0].id
  description       = "Public HTTP (redirected to HTTPS)"
}

resource "aws_security_group_rule" "codegen_apps_alb_egress_to_tasks" {
  count = var.enable_codegen_apps ? 1 : 0

  type                     = "egress"
  from_port                = 0
  to_port                  = 65535
  protocol                 = "tcp"
  source_security_group_id = aws_security_group.codegen_apps_tasks[0].id
  security_group_id        = aws_security_group.codegen_apps_alb[0].id
  description              = "TCP egress to codegen-apps tasks for health checks and traffic"
}

# -----------------------------------------------------------------------------
# Security Group: codegen-app tasks
# Ingress only from the codegen-apps ALB. Egress unrestricted so tasks can
# reach ECR (image pull), CloudWatch (logs), and whatever the user app talks
# to. Lock down later if needed.
# -----------------------------------------------------------------------------
resource "aws_security_group" "codegen_apps_tasks" {
  count = var.enable_codegen_apps ? 1 : 0

  name        = "${local.codegen_apps_name_prefix}-tasks-sg"
  description = "Codegen-apps Fargate tasks: ingress from ALB only, egress all"
  vpc_id      = local.codegen_apps_vpc_id

  tags = local.codegen_apps_tags
}

resource "aws_security_group_rule" "codegen_apps_tasks_from_alb" {
  count = var.enable_codegen_apps ? 1 : 0

  type                     = "ingress"
  from_port                = 0
  to_port                  = 65535
  protocol                 = "tcp"
  security_group_id        = aws_security_group.codegen_apps_tasks[0].id
  source_security_group_id = aws_security_group.codegen_apps_alb[0].id
  description              = "All TCP from codegen-apps ALB (per-app port enforced by target group)"
}

resource "aws_security_group_rule" "codegen_apps_tasks_egress_https" {
  count = var.enable_codegen_apps ? 1 : 0

  type              = "egress"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  security_group_id = aws_security_group.codegen_apps_tasks[0].id
  description       = "HTTPS egress for ECR pull, CloudWatch logs, and external APIs"
}

# -----------------------------------------------------------------------------
# Application Load Balancer (shared by every codegen-app in this env)
# -----------------------------------------------------------------------------
resource "aws_lb" "codegen_apps" {
  count = var.enable_codegen_apps ? 1 : 0

  name               = "${local.codegen_apps_name_prefix}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.codegen_apps_alb[0].id]
  subnets            = local.codegen_apps_public_subnet_ids

  dynamic "access_logs" {
    for_each = var.codegen_apps_enable_access_logs ? [1] : []
    content {
      bucket  = var.codegen_apps_access_logs_bucket
      prefix  = var.codegen_apps_access_logs_prefix != "" ? var.codegen_apps_access_logs_prefix : "codegen-apps/${var.environment_name}"
      enabled = true
    }
  }

  tags = local.codegen_apps_tags
}

# HTTP→HTTPS redirect (cheap; keeps every host name on HTTPS).
resource "aws_lb_listener" "codegen_apps_http_redirect" {
  count = var.enable_codegen_apps ? 1 : 0

  # Security Headers (applied to all responses including redirects)
  routing_http_response_strict_transport_security_header_value = var.strict_transport_security_header
  routing_http_response_x_content_type_options_header_value    = var.x_content_type_options_header
  routing_http_response_x_frame_options_header_value           = var.x_frame_options_header
  routing_http_response_server_enabled                         = var.server_header_enabled

  # CSP - only set if a value is provided (empty string = skip)
  routing_http_response_content_security_policy_header_value = var.content_security_policy_header != "" ? var.content_security_policy_header : null

  load_balancer_arn = aws_lb.codegen_apps[0].arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }

  tags = local.codegen_apps_tags
}

# HTTPS listener with a default 404 fixed-response. Per-app rules are added
# (and toggled active/inactive) by the codegen-apps pipeline. The cert ARN
# comes from a GitHub Environment variable, passed to the products pipeline
# as -var (same mechanism foundation uses for ALB_CERTIFICATE_ARN).
resource "aws_lb_listener" "codegen_apps_https" {
  count = var.enable_codegen_apps ? 1 : 0

  load_balancer_arn = aws_lb.codegen_apps[0].arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = var.codegen_apps_acm_certificate_arn

  # Security Headers (applied to all responses including redirects)
  routing_http_response_strict_transport_security_header_value = var.strict_transport_security_header
  routing_http_response_x_content_type_options_header_value    = var.x_content_type_options_header
  routing_http_response_x_frame_options_header_value           = var.x_frame_options_header
  routing_http_response_server_enabled                         = var.server_header_enabled

  # CSP - only set if a value is provided (empty string = skip)
  routing_http_response_content_security_policy_header_value = var.content_security_policy_header != "" ? var.content_security_policy_header : null

  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      message_body = "Unknown codegen-app host"
      status_code  = "404"
    }
  }

  tags = local.codegen_apps_tags

  lifecycle {
    precondition {
      condition     = var.codegen_apps_acm_certificate_arn != ""
      error_message = "codegen_apps_acm_certificate_arn must be set when enable_codegen_apps is true. Pass it from a GitHub Environment variable via the products pipeline (-var codegen_apps_acm_certificate_arn=...)."
    }
  }
}

# =============================================================================
# SSM Outputs — read by the codegen-apps pipeline at deploy time
# =============================================================================

resource "aws_ssm_parameter" "codegen_apps_cluster_arn" {
  count = var.enable_codegen_apps ? 1 : 0

  name        = "${local.codegen_apps_ssm_prefix}/cluster_arn"
  type        = "String"
  value       = aws_ecs_cluster.codegen_apps[0].arn
  description = "ARN of the codegen-apps ECS cluster"
  overwrite   = true

  tags = local.codegen_apps_tags
}

resource "aws_ssm_parameter" "codegen_apps_cluster_name" {
  count = var.enable_codegen_apps ? 1 : 0

  name        = "${local.codegen_apps_ssm_prefix}/cluster_name"
  type        = "String"
  value       = aws_ecs_cluster.codegen_apps[0].name
  description = "Name of the codegen-apps ECS cluster"
  overwrite   = true

  tags = local.codegen_apps_tags
}

resource "aws_ssm_parameter" "codegen_apps_task_execution_role_arn" {
  count = var.enable_codegen_apps ? 1 : 0

  name        = "${local.codegen_apps_ssm_prefix}/task_execution_role_arn"
  type        = "String"
  value       = aws_iam_role.codegen_apps_task_execution[0].arn
  description = "ARN of the ECS task-execution role used by every codegen-app task"
  overwrite   = true

  tags = local.codegen_apps_tags
}

resource "aws_ssm_parameter" "codegen_apps_task_role_arn" {
  count = var.enable_codegen_apps ? 1 : 0

  name        = "${local.codegen_apps_ssm_prefix}/task_role_arn"
  type        = "String"
  value       = aws_iam_role.codegen_apps_task[0].arn
  description = "ARN of the shared codegen-apps task role (v1: no AWS permissions attached)"
  overwrite   = true

  tags = local.codegen_apps_tags
}

resource "aws_ssm_parameter" "codegen_apps_private_subnet_ids" {
  count = var.enable_codegen_apps ? 1 : 0

  name        = "${local.codegen_apps_ssm_prefix}/private_subnet_ids"
  type        = "String"
  value       = data.aws_ssm_parameter.codegen_apps_private_subnet_ids[0].value
  description = "Comma-separated private subnet IDs where codegen-app tasks run (re-exported for convenience)"
  overwrite   = true

  tags = local.codegen_apps_tags
}

resource "aws_ssm_parameter" "codegen_apps_task_security_group_id" {
  count = var.enable_codegen_apps ? 1 : 0

  name        = "${local.codegen_apps_ssm_prefix}/task_security_group_id"
  type        = "String"
  value       = aws_security_group.codegen_apps_tasks[0].id
  description = "Security group ID assigned to codegen-app task ENIs"
  overwrite   = true

  tags = local.codegen_apps_tags
}

resource "aws_ssm_parameter" "codegen_apps_alb_arn" {
  count = var.enable_codegen_apps ? 1 : 0

  name        = "${local.codegen_apps_ssm_prefix}/alb_arn"
  type        = "String"
  value       = aws_lb.codegen_apps[0].arn
  description = "ARN of the codegen-apps ALB"
  overwrite   = true

  tags = local.codegen_apps_tags
}

resource "aws_ssm_parameter" "codegen_apps_alb_dns_name" {
  count = var.enable_codegen_apps ? 1 : 0

  name        = "${local.codegen_apps_ssm_prefix}/alb_dns_name"
  type        = "String"
  value       = aws_lb.codegen_apps[0].dns_name
  description = "DNS name of the codegen-apps ALB (for wildcard Route53 records pointing at it)"
  overwrite   = true

  tags = local.codegen_apps_tags
}

resource "aws_ssm_parameter" "codegen_apps_alb_https_listener_arn" {
  count = var.enable_codegen_apps ? 1 : 0

  name        = "${local.codegen_apps_ssm_prefix}/alb_https_listener_arn"
  type        = "String"
  value       = aws_lb_listener.codegen_apps_https[0].arn
  description = "ARN of the HTTPS listener on the codegen-apps ALB - pipelines add per-app rules to this listener"
  overwrite   = true

  tags = local.codegen_apps_tags
}

resource "aws_ssm_parameter" "codegen_apps_log_group_name" {
  count = var.enable_codegen_apps ? 1 : 0

  name        = "${local.codegen_apps_ssm_prefix}/log_group_name"
  type        = "String"
  value       = aws_cloudwatch_log_group.codegen_apps[0].name
  description = "Shared CloudWatch log group for codegen-apps; streams prefixed $${user}/$${app}/<task-id>"
  overwrite   = true

  tags = local.codegen_apps_tags
}

resource "aws_ssm_parameter" "codegen_apps_base_domain" {
  count = var.enable_codegen_apps ? 1 : 0

  name        = "${local.codegen_apps_ssm_prefix}/base_domain"
  type        = "String"
  value       = local.codegen_apps_base_domain
  description = "Base domain for codegen-app host names; pipelines compose <app>-<user>.<base-domain>"
  overwrite   = true

  tags = local.codegen_apps_tags
}
