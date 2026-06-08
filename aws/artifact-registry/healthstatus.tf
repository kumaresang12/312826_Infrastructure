# =============================================================================
# RIAI Health Status Dashboard
# =============================================================================
# Health Status application deployed on the shared SRE ECS cluster.
# This file contains healthstatus-specific resources:
#   - Task definition and ECS service
#   - Task role (minimal — no AWS service access needed currently)
#   - Target group and ALB listener rule (/healthstatus/*)
#   - CloudWatch log group
#   - Security group for healthstatus tasks
#
# Shared infrastructure (VPC, ALB, ECS cluster) is defined in sre-ecs-cluster.tf
# =============================================================================

# -----------------------------------------------------------------------------
# Variables - Health Status Application
# -----------------------------------------------------------------------------

variable "healthstatus_image_repository" {
  description = "ECR repository URI for the healthstatus image. Set by the build job."
  type        = string
  default     = ""
}

variable "healthstatus_image_tag" {
  description = "Image tag to deploy (e.g., sha-abc1234). When empty, the task definition and service are not created."
  type        = string
  default     = ""
}

variable "healthstatus_container_port" {
  description = "Port the combined nginx container listens on."
  type        = number
  default     = 80
}

variable "healthstatus_task_cpu" {
  description = "Fargate task CPU units (256 = 0.25 vCPU)."
  type        = number
  default     = 256
}

variable "healthstatus_task_memory" {
  description = "Fargate task memory in MB."
  type        = number
  default     = 512
}

variable "healthstatus_desired_count" {
  description = "Number of ECS tasks to run."
  type        = number
  default     = 1
}

variable "healthstatus_listener_priority" {
  description = "Priority for the healthstatus listener rule (lower = higher priority)."
  type        = number
  default     = 200
}

# OIDC / ESO authentication (Keycloak-backed ALB authenticate-oidc action).
# When sre_ecs_oidc_issuer is empty (default) the OIDC listener rule is
# disabled (count = 0) and a plain-forward rule is used instead.

variable "sre_ecs_oidc_issuer" {
  description = "OIDC issuer URL (Keycloak realm URL). When empty, OIDC listener rule is skipped."
  type        = string
  default     = ""
}

variable "sre_ecs_oidc_client_id" {
  description = "OIDC client ID for the ALB authenticate-oidc action."
  type        = string
  default     = ""
}

variable "sre_ecs_oidc_client_secret" {
  description = "OIDC client secret for the ALB authenticate-oidc action."
  type        = string
  default     = ""
  sensitive   = true
}

variable "sre_ecs_oidc_scope" {
  description = "OIDC scope string for the ALB authenticate-oidc action."
  type        = string
  default     = "openid email profile"
}

variable "sre_ecs_oidc_session_cookie_name" {
  description = "ALB session cookie name for the OIDC authenticate action."
  type        = string
  default     = "AWSELBAuthSessionCookie"
}

variable "sre_ecs_oidc_session_timeout" {
  description = "ALB OIDC session timeout in seconds."
  type        = number
  default     = 86400
}

variable "sre_ecs_log_retention_days" {
  description = "CloudWatch log retention in days for SRE ECS task log groups (minimum 365 for compliance)."
  type        = number
  default     = 365

  validation {
    condition     = var.sre_ecs_log_retention_days >= 365
    error_message = "Log retention must be at least 365 days for compliance."
  }
}

# -----------------------------------------------------------------------------
# Locals - Health Status
# -----------------------------------------------------------------------------

locals {
  healthstatus_name = "${var.project_name}-healthstatus"
  healthstatus_tags = merge(local.common_tags, {
    Component = "healthstatus"
    Name      = local.healthstatus_name
  })
  healthstatus_service_enabled = var.healthstatus_image_tag != "" && var.healthstatus_image_repository != ""

  # OIDC: derive enabled flag and endpoints from the issuer variable.
  # Keycloak standard endpoint paths are appended to the realm URL.
  sre_ecs_oidc_enabled                = var.sre_ecs_oidc_issuer != ""
  sre_ecs_oidc_authorization_endpoint = "${var.sre_ecs_oidc_issuer}/protocol/openid-connect/auth"
  sre_ecs_oidc_token_endpoint         = "${var.sre_ecs_oidc_issuer}/protocol/openid-connect/token"
  sre_ecs_oidc_user_info_endpoint     = "${var.sre_ecs_oidc_issuer}/protocol/openid-connect/userinfo"
}

# -----------------------------------------------------------------------------
# Security Group - Health Status Tasks
# -----------------------------------------------------------------------------

resource "aws_security_group" "healthstatus_tasks" {
  name        = "${local.healthstatus_name}-tasks-sg"
  description = "Ingress for the healthstatus ECS tasks (from ALB only)"
  vpc_id      = aws_vpc.dashboard.id

  ingress {
    description     = "Container port from ALB"
    from_port       = var.healthstatus_container_port
    to_port         = var.healthstatus_container_port
    protocol        = "tcp"
    security_groups = [aws_security_group.dashboard_alb.id]
  }

  egress {
    description = "HTTPS to AWS services (ECR, CloudWatch)"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.healthstatus_tags, { Name = "${local.healthstatus_name}-tasks-sg" })
}

# -----------------------------------------------------------------------------
# Target Group
# -----------------------------------------------------------------------------

resource "aws_lb_target_group" "healthstatus" {
  name        = local.healthstatus_name
  port        = var.healthstatus_container_port
  protocol    = "HTTP"
  target_type = "ip"
  vpc_id      = aws_vpc.dashboard.id

  health_check {
    enabled             = true
    path                = "/healthstatus/health"
    protocol            = "HTTP"
    matcher             = "200"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }

  tags = local.healthstatus_tags
}

# -----------------------------------------------------------------------------
# ALB Listener Rule - /healthstatus/*
# -----------------------------------------------------------------------------

# When OIDC is disabled: just forward to target group
resource "aws_lb_listener_rule" "healthstatus_no_auth" {
  count        = local.sre_ecs_oidc_enabled ? 0 : 1
  listener_arn = aws_lb_listener.dashboard_https.arn
  priority     = var.healthstatus_listener_priority

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.healthstatus.arn
  }

  condition {
    path_pattern {
      values = ["/healthstatus", "/healthstatus/*"]
    }
  }

  tags = local.healthstatus_tags
}

# When OIDC is enabled: authenticate then forward
resource "aws_lb_listener_rule" "healthstatus_with_auth" {
  count        = local.sre_ecs_oidc_enabled ? 1 : 0
  listener_arn = aws_lb_listener.dashboard_https.arn
  priority     = var.healthstatus_listener_priority

  action {
    type  = "authenticate-oidc"
    order = 1

    authenticate_oidc {
      issuer                 = var.sre_ecs_oidc_issuer
      authorization_endpoint = local.sre_ecs_oidc_authorization_endpoint
      token_endpoint         = local.sre_ecs_oidc_token_endpoint
      user_info_endpoint     = local.sre_ecs_oidc_user_info_endpoint
      client_id              = var.sre_ecs_oidc_client_id
      client_secret          = var.sre_ecs_oidc_client_secret
      scope                  = var.sre_ecs_oidc_scope
      session_cookie_name    = var.sre_ecs_oidc_session_cookie_name
      session_timeout        = var.sre_ecs_oidc_session_timeout

      on_unauthenticated_request = "authenticate"
    }
  }

  action {
    type             = "forward"
    order            = 2
    target_group_arn = aws_lb_target_group.healthstatus.arn
  }

  condition {
    path_pattern {
      values = ["/healthstatus", "/healthstatus/*"]
    }
  }

  tags = local.healthstatus_tags
}

# -----------------------------------------------------------------------------
# CloudWatch Logs
# -----------------------------------------------------------------------------

resource "aws_cloudwatch_log_group" "healthstatus" {
  name              = "/aws/ecs/${local.healthstatus_name}"
  retention_in_days = var.sre_ecs_log_retention_days
  kms_key_id        = aws_kms_key.dashboard_logs.arn
  tags              = local.healthstatus_tags
}

# -----------------------------------------------------------------------------
# IAM - Health Status Task Role
# -----------------------------------------------------------------------------

resource "aws_iam_role" "healthstatus_task" {
  name = "${local.healthstatus_name}-task"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = local.healthstatus_tags
}

# -----------------------------------------------------------------------------
# ECS Task Definition
# -----------------------------------------------------------------------------

resource "aws_ecs_task_definition" "healthstatus" {
  count                    = local.healthstatus_service_enabled ? 1 : 0
  family                   = local.healthstatus_name
  cpu                      = var.healthstatus_task_cpu
  memory                   = var.healthstatus_task_memory
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  execution_role_arn       = aws_iam_role.dashboard_task_execution.arn
  task_role_arn            = aws_iam_role.healthstatus_task.arn

  container_definitions = jsonencode([{
    name      = "healthstatus"
    image     = "${var.healthstatus_image_repository}:${var.healthstatus_image_tag}"
    essential = true

    portMappings = [{
      containerPort = var.healthstatus_container_port
      protocol      = "tcp"
    }]

    environment = [
      { name = "APP_ENV",            value = "production" },
      { name = "LOG_LEVEL",          value = "INFO" },
      { name = "API_ROOT_PATH",      value = "" },
      { name = "CORS_ORIGINS",       value = "https://sre-utilities.riai-le.accenture.com" },
      { name = "DATA_DIR",           value = "/app/backend/data" },
      { name = "OIDC_ENABLED",       value = tostring(local.sre_ecs_oidc_enabled) },
      { name = "OIDC_ISSUER",        value = var.sre_ecs_oidc_issuer },
      { name = "OIDC_CLIENT_ID",     value = var.sre_ecs_oidc_client_id },
      { name = "AWS_DEFAULT_REGION", value = data.aws_region.current.name },
    ]

    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.healthstatus.name
        awslogs-region        = data.aws_region.current.name
        awslogs-stream-prefix = "ecs"
      }
    }

    healthCheck = {
      command     = ["CMD-SHELL", "wget -q --spider http://127.0.0.1:${var.healthstatus_container_port}/healthstatus/health || exit 1"]
      interval    = 30
      timeout     = 5
      retries     = 3
      startPeriod = 25
    }
  }])

  tags = local.healthstatus_tags
}

# -----------------------------------------------------------------------------
# ECS Service
# -----------------------------------------------------------------------------

resource "aws_ecs_service" "healthstatus" {
  count           = local.healthstatus_service_enabled ? 1 : 0
  name            = local.healthstatus_name
  cluster         = aws_ecs_cluster.dashboard.id
  task_definition = aws_ecs_task_definition.healthstatus[0].arn
  desired_count   = var.healthstatus_desired_count
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = aws_subnet.dashboard_private[*].id
    security_groups  = [aws_security_group.healthstatus_tasks.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.healthstatus.arn
    container_name   = "healthstatus"
    container_port   = var.healthstatus_container_port
  }

  deployment_minimum_healthy_percent = 50
  deployment_maximum_percent         = 200

  depends_on = [
    aws_lb_listener.dashboard_http,
    aws_lb_listener.dashboard_https,
    aws_lb_listener_rule.healthstatus_no_auth,
    aws_lb_listener_rule.healthstatus_with_auth,
  ]

  tags = local.healthstatus_tags
}
