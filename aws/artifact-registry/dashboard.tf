# =============================================================================
# RIAI Deployment Dashboard
# =============================================================================
# Dashboard application deployed on the shared SRE ECS cluster.
# This file contains dashboard-specific resources:
#   - Task definition and ECS service
#   - Task role (S3 read permissions for artifacts bucket)
#   - Target group and ALB listener rule (/dashboard/*)
#   - CloudWatch log group
#   - Security group for dashboard tasks
#
# Shared infrastructure (VPC, ALB, ECS cluster) is defined in sre-ecs-cluster.tf
# =============================================================================

# -----------------------------------------------------------------------------
# Variables - Dashboard Application
# -----------------------------------------------------------------------------

variable "dashboard_image_repository" {
  description = "ECR repository URI for the dashboard image (e.g., <acct>.dkr.ecr.<region>.amazonaws.com/reinvention-ai/riai-dashboard). Set by the build-dashboard-image job."
  type        = string
  default     = ""
}

variable "dashboard_image_tag" {
  description = "Image tag to deploy (e.g., sha-abc1234). When empty, the task definition and service are not created."
  type        = string
  default     = ""
}

variable "dashboard_container_port" {
  description = "Port the Streamlit container listens on."
  type        = number
  default     = 8501
}

variable "dashboard_task_cpu" {
  description = "Fargate task CPU units (256 = 0.25 vCPU)."
  type        = number
  default     = 256
}

variable "dashboard_task_memory" {
  description = "Fargate task memory in MB."
  type        = number
  default     = 512
}

variable "dashboard_desired_count" {
  description = "Number of ECS tasks to run."
  type        = number
  default     = 1
}

variable "dashboard_github_token" {
  description = "GitHub token used by the 'Technical components' view to read tags from the Infrastructure repo. When empty, the view shows a setup warning. For production, swap this for an SSM SecureString or Secrets Manager reference."
  type        = string
  default     = ""
  sensitive   = true
}

variable "dashboard_infra_repo" {
  description = "GitHub repository (org/name) the dashboard should query for deployment tags."
  type        = string
  default     = "Accenture-NEU/312826_Infrastructure"
}

variable "dashboard_listener_priority" {
  description = "Priority for the dashboard listener rule (lower = higher priority)."
  type        = number
  default     = 100
}

# -----------------------------------------------------------------------------
# Locals - Dashboard
# -----------------------------------------------------------------------------

locals {
  dashboard_name = "${var.project_name}-dashboard"
  dashboard_tags = merge(local.common_tags, {
    Component   = "dashboard"
    Application = "dashboard"
    Name        = local.dashboard_name
  })
  dashboard_service_enabled = var.dashboard_image_tag != "" && var.dashboard_image_repository != ""
}

# -----------------------------------------------------------------------------
# Security Group - Dashboard Tasks
# -----------------------------------------------------------------------------

resource "aws_security_group" "dashboard_tasks" {
  name        = "${local.dashboard_name}-tasks-sg"
  description = "Ingress for the dashboard ECS tasks (from ALB only)"
  vpc_id      = aws_vpc.dashboard.id

  ingress {
    description     = "Container port from ALB"
    from_port       = var.dashboard_container_port
    to_port         = var.dashboard_container_port
    protocol        = "tcp"
    security_groups = [aws_security_group.dashboard_alb.id]
  }

  egress {
    description = "HTTPS to AWS services (ECR, S3, CloudWatch)"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.dashboard_tags, { Name = "${local.dashboard_name}-tasks-sg" })
}

# -----------------------------------------------------------------------------
# Target Group
# -----------------------------------------------------------------------------

resource "aws_lb_target_group" "dashboard" {
  name        = local.dashboard_name
  port        = var.dashboard_container_port
  protocol    = "HTTP"
  target_type = "ip"
  vpc_id      = aws_vpc.dashboard.id

  health_check {
    enabled             = true
    path                = "/_stcore/health"
    protocol            = "HTTP"
    matcher             = "200"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }

  # Streamlit relies on websockets — sticky sessions keep clients pinned
  # to the same task so the websocket upgrade survives.
  stickiness {
    type            = "lb_cookie"
    enabled         = true
    cookie_duration = 86400
  }

  tags = local.dashboard_tags
}

# -----------------------------------------------------------------------------
# ALB Listener Rule - /dashboard/*
# -----------------------------------------------------------------------------

# When OIDC is disabled: just forward to target group
resource "aws_lb_listener_rule" "dashboard_no_auth" {
  count        = local.sre_ecs_oidc_enabled ? 0 : 1
  listener_arn = aws_lb_listener.dashboard_https.arn
  priority     = var.dashboard_listener_priority

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.dashboard.arn
  }

  condition {
    path_pattern {
      values = ["/dashboard", "/dashboard/*"]
    }
  }

  tags = local.dashboard_tags
}

# When OIDC is enabled: authenticate then forward
resource "aws_lb_listener_rule" "dashboard_with_auth" {
  count        = local.sre_ecs_oidc_enabled ? 1 : 0
  listener_arn = aws_lb_listener.dashboard_https.arn
  priority     = var.dashboard_listener_priority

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
    target_group_arn = aws_lb_target_group.dashboard.arn
  }

  condition {
    path_pattern {
      values = ["/dashboard", "/dashboard/*"]
    }
  }

  tags = local.dashboard_tags
}

# -----------------------------------------------------------------------------
# CloudWatch Logs
# -----------------------------------------------------------------------------

resource "aws_cloudwatch_log_group" "dashboard" {
  name              = "/aws/ecs/${local.dashboard_name}"
  retention_in_days = var.sre_ecs_log_retention_days
  kms_key_id        = aws_kms_key.dashboard_logs.arn
  tags              = local.dashboard_tags
}

# -----------------------------------------------------------------------------
# IAM - Dashboard Task Role (S3 read on artifacts bucket)
# -----------------------------------------------------------------------------

resource "aws_iam_role" "dashboard_task" {
  name = "${local.dashboard_name}-task"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = local.dashboard_tags
}

resource "aws_iam_role_policy" "dashboard_task_s3_read" {
  name = "artifacts-s3-read"
  role = aws_iam_role.dashboard_task.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "s3:GetObject",
        "s3:GetObjectVersion",
        "s3:ListBucket",
        "s3:GetBucketLocation"
      ]
      Resource = [
        aws_s3_bucket.artifacts.arn,
        "${aws_s3_bucket.artifacts.arn}/*"
      ]
    }]
  })
}

# -----------------------------------------------------------------------------
# ECS Task Definition
# -----------------------------------------------------------------------------

resource "aws_ecs_task_definition" "dashboard" {
  count                    = local.dashboard_service_enabled ? 1 : 0
  family                   = local.dashboard_name
  cpu                      = var.dashboard_task_cpu
  memory                   = var.dashboard_task_memory
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  execution_role_arn       = aws_iam_role.dashboard_task_execution.arn
  task_role_arn            = aws_iam_role.dashboard_task.arn

  container_definitions = jsonencode([{
    name      = "dashboard"
    image     = "${var.dashboard_image_repository}:${var.dashboard_image_tag}"
    essential = true

    portMappings = [{
      containerPort = var.dashboard_container_port
      protocol      = "tcp"
    }]

    environment = concat(
      [
        { name = "AWS_DEFAULT_REGION", value = data.aws_region.current.name },
        { name = "ARTIFACTS_BUCKET", value = aws_s3_bucket.artifacts.id },
        { name = "INFRA_REPO", value = var.dashboard_infra_repo },
        { name = "OIDC_ENABLED", value = tostring(local.sre_ecs_oidc_enabled) },
        # Streamlit base path for serving under /dashboard
        { name = "STREAMLIT_SERVER_BASE_URL_PATH", value = "/dashboard" },
      ],
      var.dashboard_github_token != "" ? [
        { name = "GITHUB_TOKEN", value = var.dashboard_github_token },
      ] : [],
      local.sre_ecs_oidc_enabled ? [
        { name = "OIDC_ISSUER", value = var.sre_ecs_oidc_issuer },
      ] : []
    )

    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.dashboard.name
        awslogs-region        = data.aws_region.current.name
        awslogs-stream-prefix = "ecs"
      }
    }

    healthCheck = {
      command     = ["CMD-SHELL", "python -c \"import urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:${var.dashboard_container_port}/_stcore/health',timeout=3).status==200 else 1)\""]
      interval    = 30
      timeout     = 5
      retries     = 3
      startPeriod = 20
    }
  }])

  tags = local.dashboard_tags
}

# -----------------------------------------------------------------------------
# ECS Service
# -----------------------------------------------------------------------------

resource "aws_ecs_service" "dashboard" {
  count           = local.dashboard_service_enabled ? 1 : 0
  name            = local.dashboard_name
  cluster         = aws_ecs_cluster.dashboard.id
  task_definition = aws_ecs_task_definition.dashboard[0].arn
  desired_count   = var.dashboard_desired_count
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = aws_subnet.dashboard_private[*].id
    security_groups  = [aws_security_group.dashboard_tasks.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.dashboard.arn
    container_name   = "dashboard"
    container_port   = var.dashboard_container_port
  }

  deployment_minimum_healthy_percent = 50
  deployment_maximum_percent         = 200

  depends_on = [
    aws_lb_listener.dashboard_http,
    aws_nat_gateway.dashboard,
  ]

  tags = local.dashboard_tags

  lifecycle {
    ignore_changes = [desired_count]
  }
}

# -----------------------------------------------------------------------------
# Outputs - Dashboard
# -----------------------------------------------------------------------------

output "dashboard_url" {
  description = "URL to access the dashboard (HTTPS)."
  value       = "https://${aws_lb.dashboard.dns_name}/dashboard"
}

output "dashboard_image" {
  description = "Image URI currently configured for the dashboard task."
  value       = local.dashboard_service_enabled ? "${var.dashboard_image_repository}:${var.dashboard_image_tag}" : "(not deployed yet)"
}

output "dashboard_log_group" {
  description = "CloudWatch log group for the dashboard task."
  value       = aws_cloudwatch_log_group.dashboard.name
}
