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
  default     = 8080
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
    description = "HTTPS to AWS services (ECR, CloudWatch, S3, Secrets Manager)"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "SMTP to Proofpoint relay (STARTTLS on port 587)"
    from_port   = 587
    to_port     = 587
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.healthstatus_tags, { Name = "${local.healthstatus_name}-tasks-sg" })
}

# -----------------------------------------------------------------------------
# Target Group
# -----------------------------------------------------------------------------

resource "aws_lb_target_group" "healthstatus" {
  name_prefix = "hs-"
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

  lifecycle {
    create_before_destroy = true
  }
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

# S3 read/write for monitoring alerts bucket (poller reads results, writes state/config)
resource "aws_iam_role_policy" "healthstatus_task_s3_monitoring" {
  name = "monitoring-s3-access"
  role = aws_iam_role.healthstatus_task.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "s3:GetObject",
        "s3:GetObjectVersion",
        "s3:ListBucket",
        "s3:GetBucketLocation",
        "s3:PutObject",
      ]
      Resource = [
        "arn:aws:s3:::riai-monitoring-952787156724-us-east-1-an",
        "arn:aws:s3:::riai-monitoring-952787156724-us-east-1-an/*"
      ]
    }]
  })
}

# Secrets Manager read for SMTP credentials (Proofpoint relay password)
resource "aws_iam_role_policy" "healthstatus_task_secrets" {
  name = "smtp-secrets-read"
  role = aws_iam_role.healthstatus_task.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["secretsmanager:GetSecretValue"]
      Resource = ["arn:aws:secretsmanager:us-east-1:952787156724:secret:dev/smtp_appcredentials-fZAUyD"]
    }]
  })
}

# Bedrock invoke access for admin chat (Haiku default, Sonnet available for upgrade)
resource "aws_iam_role_policy" "healthstatus_task_bedrock" {
  name = "bedrock-chat"
  role = aws_iam_role.healthstatus_task.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = ["bedrock:InvokeModel"]
      Resource = [
        "arn:aws:bedrock:us-east-1::foundation-model/anthropic.claude-3-5-haiku-20241022-v1:0",
        "arn:aws:bedrock:us-east-1::foundation-model/anthropic.claude-sonnet-4-6",
        "arn:aws:bedrock:us-east-1:952787156724:inference-profile/us.anthropic.claude-3-5-haiku-20241022-v1:0",
        "arn:aws:bedrock:us-east-1:952787156724:inference-profile/us.anthropic.claude-sonnet-4-6",
        "arn:aws:bedrock:*:*:inference-profile/us.anthropic.*",
      ]
    }]
  })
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
      # S3 Monitoring Poller
      { name = "ALERTS_POLLER_ENABLED",      value = "true" },
      { name = "ALERTS_S3_BUCKET",           value = "riai-monitoring-952787156724-us-east-1-an" },
      { name = "ALERTS_S3_PREFIX",           value = "monitoring/" },
      { name = "ALERTS_S3_CONFIG_KEY",       value = "config/healthstatus-poller.json" },
      { name = "ALERTS_S3_STATE_KEY",        value = "config/healthstatus-poller-state.json" },
      { name = "ALERTS_POLL_INTERVAL_SECONDS", value = "300" },
      # SMTP Email Sender (Proofpoint)
      { name = "SMTP_ENABLED",         value = "true" },
      { name = "SMTP_HOST",            value = "smtp-eu.ser.proofpoint.com" },
      { name = "SMTP_PORT",            value = "587" },
      { name = "SMTP_USER_ID",         value = "423522d0-3fa9-491b-a02a-86a6aedf7154" },
      { name = "SMTP_FROM_ADDRESS",    value = "healthstatus-noreply@accenture.com" },
      { name = "SMTP_SECRET_ARN",      value = "arn:aws:secretsmanager:us-east-1:952787156724:secret:dev/smtp_appcredentials-fZAUyD" },
      { name = "SMTP_TEST_RECIPIENT",  value = "carlos.e.garcia@accenture.com" },
      # Admin chat (Bedrock)
      { name = "CHAT_ENABLED",    value = "true" },
      { name = "CHAT_MODEL_KEY",  value = "haiku" },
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
      command     = ["CMD-SHELL", "wget -q -O /dev/null http://127.0.0.1:${var.healthstatus_container_port}/healthstatus/health || exit 1"]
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
