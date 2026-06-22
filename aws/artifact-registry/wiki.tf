# =============================================================================
# Vaultmark Wiki
# =============================================================================
# Markdown knowledge portal deployed on the shared SRE ECS cluster, served at
# /wiki/ behind the shared HTTPS ALB with Keycloak OIDC authentication.
#
# Uses the prebuilt Vaultmark container (ghcr.io/<OWNER>/<REPO>:<TAG>):
#   - Next.js portal on port 3000, basePath=/wiki
#   - Health check: GET /wiki/api/vaults
#   - Runs as non-root uid 1000
#   - No built-in auth (ALB OIDC handles it)
#
# This file contains wiki-specific resources only:
#   - Task definition and ECS service
#   - Task role (S3 access + optional Bedrock)
#   - Target group and ALB listener rule (/wiki, /wiki/*)
#   - CloudWatch log group
#   - Security group for wiki tasks
#
# Shared infrastructure (VPC, ALB, ECS cluster, task execution role, OIDC
# config) is defined in sre-ecs-cluster.tf.
#
# Bedrock agent features are toggled via wiki_enable_bedrock variable.
# When off (default), no Bedrock IAM policy is attached.
# =============================================================================

# -----------------------------------------------------------------------------
# Variables - Wiki Application
# -----------------------------------------------------------------------------

variable "wiki_image_repository" {
  description = "Container image repository for the wiki (e.g., ghcr.io/<OWNER>/<REPO>). Set by the workflow."
  type        = string
  default     = ""
}

variable "wiki_image_tag" {
  description = "Image tag to deploy (e.g., sha-abc1234). When empty, the task definition and service are not created."
  type        = string
  default     = ""
}

variable "wiki_container_port" {
  description = "Port the Vaultmark container listens on."
  type        = number
  default     = 3000
}

variable "wiki_task_cpu" {
  description = "Fargate task CPU units (512 = 0.5 vCPU)."
  type        = number
  default     = 512
}

variable "wiki_task_memory" {
  description = "Fargate task memory in MB."
  type        = number
  default     = 1024
}

variable "wiki_desired_count" {
  description = "Number of ECS tasks to run."
  type        = number
  default     = 1
}

variable "wiki_listener_priority" {
  description = "Priority for the wiki listener rule (lower = higher priority)."
  type        = number
  default     = 300
}

variable "wiki_vault_prefix" {
  description = "Key prefix inside the vault bucket (no leading/trailing slash)."
  type        = string
  default     = "wiki"
}

variable "wiki_vault_region" {
  description = "AWS region of the vault bucket."
  type        = string
  default     = "us-east-1"
}

variable "wiki_vault_id" {
  description = "Display id/name of the vault, shown in the UI top bar."
  type        = string
  default     = "default"
}

variable "wiki_enable_bedrock" {
  description = "Enable Bedrock access for the ask-wiki agent (FEATURE_AGENT=on). When false, agent and curation are disabled."
  type        = bool
  default     = false
}

variable "wiki_bedrock_model_arns" {
  description = "Bedrock model/inference-profile ARNs the wiki task is allowed to invoke."
  type        = list(string)
  default = [
    "arn:aws:bedrock:us-east-1::foundation-model/amazon.nova-2-lite-v1:0",
    "arn:aws:bedrock:us-east-1::foundation-model/anthropic.claude-sonnet-4-6",
    "arn:aws:bedrock:us-east-1::foundation-model/anthropic.claude-haiku-4-5-20251001-v1:0",
    "arn:aws:bedrock:*:*:inference-profile/us.amazon.nova-2-lite-v1:0",
    "arn:aws:bedrock:*:*:inference-profile/us.anthropic.claude-sonnet-4-6",
    "arn:aws:bedrock:*:*:inference-profile/us.anthropic.claude-haiku-4-5-20251001-v1:0",
  ]
}

# -----------------------------------------------------------------------------
# Locals - Wiki
# -----------------------------------------------------------------------------

locals {
  wiki_name = "${var.project_name}-wiki"
  wiki_tags = merge(local.common_tags, {
    Component = "wiki"
    Name      = local.wiki_name
  })
  wiki_service_enabled   = var.wiki_image_tag != "" && var.wiki_image_repository != ""
  wiki_vault_bucket      = aws_s3_bucket.artifacts.id
  wiki_vault_prefix_glob = var.wiki_vault_prefix != "" ? ["${var.wiki_vault_prefix}", "${var.wiki_vault_prefix}/*"] : ["*"]
}

# -----------------------------------------------------------------------------
# Security Group - Wiki Tasks
# -----------------------------------------------------------------------------

resource "aws_security_group" "wiki_tasks" {
  name        = "${local.wiki_name}-tasks-sg"
  description = "Ingress for the wiki ECS tasks (from ALB only)"
  vpc_id      = aws_vpc.dashboard.id

  ingress {
    description     = "Container port from ALB"
    from_port       = var.wiki_container_port
    to_port         = var.wiki_container_port
    protocol        = "tcp"
    security_groups = [aws_security_group.dashboard_alb.id]
  }

  egress {
    description = "HTTPS to AWS services (ECR, CloudWatch, S3)"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.wiki_tags, { Name = "${local.wiki_name}-tasks-sg" })
}

# -----------------------------------------------------------------------------
# Target Group
# -----------------------------------------------------------------------------

resource "aws_lb_target_group" "wiki" {
  name_prefix = "wiki-"
  port        = var.wiki_container_port
  protocol    = "HTTP"
  target_type = "ip"
  vpc_id      = aws_vpc.dashboard.id

  health_check {
    enabled             = true
    path                = "/wiki/api/vaults"
    protocol            = "HTTP"
    matcher             = "200"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }

  tags = local.wiki_tags

  lifecycle {
    create_before_destroy = true
  }
}

# -----------------------------------------------------------------------------
# ALB Listener Rule - /wiki, /wiki/*
# -----------------------------------------------------------------------------

# When OIDC is disabled: just forward to target group
resource "aws_lb_listener_rule" "wiki_no_auth" {
  count        = local.sre_ecs_oidc_enabled ? 0 : 1
  listener_arn = aws_lb_listener.dashboard_https.arn
  priority     = var.wiki_listener_priority

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.wiki.arn
  }

  condition {
    path_pattern {
      values = ["/wiki", "/wiki/*"]
    }
  }

  tags = local.wiki_tags
}

# When OIDC is enabled: authenticate then forward
resource "aws_lb_listener_rule" "wiki_with_auth" {
  count        = local.sre_ecs_oidc_enabled ? 1 : 0
  listener_arn = aws_lb_listener.dashboard_https.arn
  priority     = var.wiki_listener_priority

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
    target_group_arn = aws_lb_target_group.wiki.arn
  }

  condition {
    path_pattern {
      values = ["/wiki", "/wiki/*"]
    }
  }

  tags = local.wiki_tags
}

# -----------------------------------------------------------------------------
# CloudWatch Logs
# -----------------------------------------------------------------------------

resource "aws_cloudwatch_log_group" "wiki" {
  name              = "/aws/ecs/${local.wiki_name}"
  retention_in_days = var.sre_ecs_log_retention_days
  kms_key_id        = aws_kms_key.dashboard_logs.arn
  tags              = local.wiki_tags
}

# -----------------------------------------------------------------------------
# IAM - Wiki Task Role
# -----------------------------------------------------------------------------

resource "aws_iam_role" "wiki_task" {
  name = "${local.wiki_name}-task"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = local.wiki_tags
}

# Read-only S3 access to the Markdown vault bucket. Created only when a vault
# bucket is configured.
resource "aws_iam_role_policy" "wiki_task_s3_vault" {
  count = local.wiki_service_enabled ? 1 : 0
  name  = "vault-s3-read"
  role  = aws_iam_role.wiki_task.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "VaultBucketList"
        Effect   = "Allow"
        Action   = ["s3:ListBucket", "s3:GetBucketLocation"]
        Resource = [aws_s3_bucket.artifacts.arn]
        Condition = {
          StringLike = { "s3:prefix" = local.wiki_vault_prefix_glob }
        }
      },
      {
        Sid      = "VaultObjectsRead"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:GetObjectVersion"]
        Resource = var.wiki_vault_prefix != "" ? ["${aws_s3_bucket.artifacts.arn}/${var.wiki_vault_prefix}/*"] : ["${aws_s3_bucket.artifacts.arn}/*"]
      }
    ]
  })
}

# Bedrock InvokeModel access — only when the agent feature is enabled.
resource "aws_iam_role_policy" "wiki_task_bedrock" {
  count = var.wiki_enable_bedrock ? 1 : 0
  name  = "bedrock-invoke"
  role  = aws_iam_role.wiki_task.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid      = "BedrockInvoke"
      Effect   = "Allow"
      Action   = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
      Resource = var.wiki_bedrock_model_arns
    }]
  })
}

# -----------------------------------------------------------------------------
# ECS Task Definition
# -----------------------------------------------------------------------------

resource "aws_ecs_task_definition" "wiki" {
  count                    = local.wiki_service_enabled ? 1 : 0
  family                   = local.wiki_name
  cpu                      = var.wiki_task_cpu
  memory                   = var.wiki_task_memory
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  execution_role_arn       = aws_iam_role.dashboard_task_execution.arn
  task_role_arn            = aws_iam_role.wiki_task.arn

  container_definitions = jsonencode([{
    name      = "wiki"
    image     = "${var.wiki_image_repository}:${var.wiki_image_tag}"
    essential = true

    portMappings = [{
      containerPort = var.wiki_container_port
      protocol      = "tcp"
    }]

    environment = [
      { name = "NODE_ENV", value = "production" },
      { name = "HOSTNAME", value = "0.0.0.0" },
      { name = "AWS_DEFAULT_REGION", value = data.aws_region.current.name },
      { name = "AWS_REGION", value = data.aws_region.current.name },
      # Vault (S3) — source of truth
      { name = "VAULT_BUCKET", value = local.wiki_vault_bucket },
      { name = "VAULT_PREFIX", value = var.wiki_vault_prefix },
      { name = "VAULT_REGION", value = data.aws_region.current.name },
      { name = "VAULT_ID", value = var.wiki_vault_id },
      # Bedrock-backed features: controlled by wiki_enable_bedrock variable.
      { name = "FEATURE_AGENT", value = var.wiki_enable_bedrock ? "on" : "off" },
      { name = "FEATURE_CURATE", value = var.wiki_enable_bedrock ? "on" : "off" },
      # Theme plugins loaded from S3 on start
      { name = "THEME_VAULT_PREFIX", value = "_themes" },
      { name = "THEME_DEFAULT", value = "accenture" },
    ]

    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.wiki.name
        awslogs-region        = data.aws_region.current.name
        awslogs-stream-prefix = "ecs"
      }
    }

    healthCheck = {
      command     = ["CMD-SHELL", "wget -q -O /dev/null http://127.0.0.1:${var.wiki_container_port}/wiki/api/vaults || exit 1"]
      interval    = 30
      timeout     = 5
      retries     = 3
      startPeriod = 25
    }
  }])

  tags = local.wiki_tags
}

# -----------------------------------------------------------------------------
# ECS Service
# -----------------------------------------------------------------------------

resource "aws_ecs_service" "wiki" {
  count           = local.wiki_service_enabled ? 1 : 0
  name            = local.wiki_name
  cluster         = aws_ecs_cluster.dashboard.id
  task_definition = aws_ecs_task_definition.wiki[0].arn
  desired_count   = var.wiki_desired_count
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = aws_subnet.dashboard_private[*].id
    security_groups  = [aws_security_group.wiki_tasks.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.wiki.arn
    container_name   = "wiki"
    container_port   = var.wiki_container_port
  }

  deployment_minimum_healthy_percent = 50
  deployment_maximum_percent         = 200

  depends_on = [
    aws_lb_listener.dashboard_http,
    aws_lb_listener.dashboard_https,
    aws_lb_listener_rule.wiki_no_auth,
    aws_lb_listener_rule.wiki_with_auth,
  ]

  tags = local.wiki_tags
}
