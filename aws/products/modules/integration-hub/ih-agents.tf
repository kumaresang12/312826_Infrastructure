# =============================================================================
# Integration Hub Agents — ECS Fargate Substrate
# =============================================================================
#
# Per-environment AWS resources that host Integration Hub agent workloads:
#
#   * ECS Fargate cluster shared by all ih-agents in this env
#   * Shared ALB with HTTPS listener; default action is a 404 fixed-response.
#     Per-agent listener rules are added by the deployment pipeline.
#   * One CloudWatch log group; ih-agent tasks write streams prefixed
#     by agent name/instance.
#   * Task-execution role with standard ECS permissions.
#   * Shared task role with broader permissions (same as canvas-irsa):
#     Bedrock, Lambda, ECR, S3, IAM, Logs, Secrets Manager.
#   * Security groups for the ALB and for tasks.
#   * SSM parameters under /${var.environment_name}/riai/integration_hub/ih-agents/...
#     read by the deployment pipeline at deploy time.
#
# Everything is gated by var.enable_ih_agents so Integration Hub can be
# deployed to an environment without bringing up the agents substrate.
# =============================================================================

# -----------------------------------------------------------------------------
# Current AWS context (account ID and region)
# -----------------------------------------------------------------------------
data "aws_caller_identity" "ih_agents" {
  count = var.enable_ih_agents ? 1 : 0
}

data "aws_region" "ih_agents" {
  count = var.enable_ih_agents ? 1 : 0
}

# -----------------------------------------------------------------------------
# Locals
# -----------------------------------------------------------------------------
locals {
  ih_agents_name_prefix = "${var.environment_name}-ih-agents"
  ih_agents_log_group   = "/aws/ecs/${var.environment_name}/ih-agents"
  ih_agents_ssm_prefix  = "${local.ssm_prefix}/integration_hub/ih-agents"

  # Per-env base domain for ih-agent host names. Passed from parent products module,
  # which constructs it with subdomain_name (not environment_name).
  ih_agents_base_domain = var.ih_agents_base_domain

  # TODO S3 bucket for ih-agent artifacts -> Shared with Canvas, cross product dependency!!
  ih_agents_artifacts_bucket = "riai-${var.environment_name}-builder-agent-artifacts"

  ih_agents_tags = merge(var.tags, {
    Application = "integration_hub"
    Subsystem   = "ih-agents"
  })

  # Account info for IAM policies
  ih_agents_account_id = var.enable_ih_agents ? data.aws_caller_identity.ih_agents[0].account_id : ""
}

# -----------------------------------------------------------------------------
# SSM inputs — discover VPC and subnet IDs published by foundation/network
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "ih_agents_vpc_id" {
  count = var.enable_ih_agents ? 1 : 0
  name  = "${local.ssm_prefix}/vpc/id"
}

# Look up VPC details (CIDR block) for security group rules
data "aws_vpc" "ih_agents" {
  count = var.enable_ih_agents ? 1 : 0
  id    = data.aws_ssm_parameter.ih_agents_vpc_id[0].value
}

data "aws_ssm_parameter" "ih_agents_private_subnet_ids" {
  count = var.enable_ih_agents ? 1 : 0
  # Private subnets where workloads run. Published by the Network module.
  name = "${local.ssm_prefix}/network/eks_subnet_ids"
}

data "aws_ssm_parameter" "ih_agents_public_subnet_ids" {
  count = var.enable_ih_agents ? 1 : 0
  # Public subnets used by the ih-agents ALB.
  name = "${local.ssm_prefix}/network/gateway_subnet_ids"
}

locals {
  ih_agents_vpc_id             = try(data.aws_ssm_parameter.ih_agents_vpc_id[0].value, "")
  ih_agents_private_subnet_ids = try(split(",", data.aws_ssm_parameter.ih_agents_private_subnet_ids[0].value), [])
  ih_agents_public_subnet_ids  = try(split(",", data.aws_ssm_parameter.ih_agents_public_subnet_ids[0].value), [])
}

# -----------------------------------------------------------------------------
# ECS Cluster + Fargate capacity providers
# -----------------------------------------------------------------------------
resource "aws_ecs_cluster" "ih_agents" {
  count = var.enable_ih_agents ? 1 : 0

  name = local.ih_agents_name_prefix

  setting {
    name  = "containerInsights"
    value = var.ih_agents_container_insights ? "enabled" : "disabled"
  }

  tags = local.ih_agents_tags
}

resource "aws_ecs_cluster_capacity_providers" "ih_agents" {
  count = var.enable_ih_agents ? 1 : 0

  cluster_name       = aws_ecs_cluster.ih_agents[0].name
  capacity_providers = var.ih_agents_enable_fargate_spot ? ["FARGATE", "FARGATE_SPOT"] : ["FARGATE"]

  default_capacity_provider_strategy {
    capacity_provider = "FARGATE"
    weight            = 1
    base              = 1
  }
}

# -----------------------------------------------------------------------------
# CloudWatch Log Group (shared across all ih-agents in this env)
# -----------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "ih_agents" {
  count = var.enable_ih_agents ? 1 : 0

  name              = local.ih_agents_log_group
  retention_in_days = var.ih_agents_log_retention_days

  tags = local.ih_agents_tags
}

# -----------------------------------------------------------------------------
# IAM: ECS Task Execution Role
# Used by the ECS agent to pull images from ECR and write task logs.
# -----------------------------------------------------------------------------
resource "aws_iam_role" "ih_agents_task_execution" {
  count = var.enable_ih_agents ? 1 : 0

  name = "${local.ih_agents_name_prefix}-task-exec"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = local.ih_agents_tags
}

resource "aws_iam_role_policy_attachment" "ih_agents_task_execution_managed" {
  count = var.enable_ih_agents ? 1 : 0

  role       = aws_iam_role.ih_agents_task_execution[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role_policy" "ih_agents_task_execution_logs" {
  count = var.enable_ih_agents ? 1 : 0

  name = "logs-write"
  role = aws_iam_role.ih_agents_task_execution[0].name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "logs:CreateLogStream",
        "logs:PutLogEvents",
      ]
      Resource = "${aws_cloudwatch_log_group.ih_agents[0].arn}:*"
    }]
  })
}

resource "aws_iam_role_policy" "ih_agents_task_execution_secrets" {
  count = var.enable_ih_agents ? 1 : 0

  name = "secrets-read"
  role = aws_iam_role.ih_agents_task_execution[0].name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "secretsmanager:GetSecretValue",
      ]
      Resource = "arn:aws:secretsmanager:${data.aws_region.ih_agents[0].name}:${local.ih_agents_account_id}:secret:${var.environment_name}-ih-agents/*"
    }]
  })
}

# -----------------------------------------------------------------------------
# IAM: Shared IH-Agents Task Role
# Every ih-agent in this env runs under this single role.
# This role has broader permissions (same as canvas-irsa) for Bedrock,
# Lambda, ECR, S3, IAM, Logs, and Secrets Manager.
# -----------------------------------------------------------------------------
resource "aws_iam_role" "ih_agents_task" {
  count = var.enable_ih_agents ? 1 : 0

  name        = "${local.ih_agents_name_prefix}-task-role"
  description = "Shared task role for every ih-agent in this env. Has broader permissions for Bedrock, Lambda, ECR, S3, IAM, Logs."

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = local.ih_agents_tags
}

# -----------------------------------------------------------------------------
# IAM Policy: Bedrock Agent Access
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "ih_agents_bedrock_access" {
  count = var.enable_ih_agents ? 1 : 0

  statement {
    sid    = "AgentAccess"
    effect = "Allow"
    actions = [
      "bedrock:InvokeAgent",
      "bedrock:Retrieve",
      "bedrock:RetrieveAndGenerate"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "ih_agents_bedrock_access" {
  count = var.enable_ih_agents ? 1 : 0

  name        = "${local.ih_agents_name_prefix}-bedrock-access"
  description = "Allow IH-Agents to invoke Bedrock agents and retrieve from knowledge bases"
  policy      = data.aws_iam_policy_document.ih_agents_bedrock_access[0].json

  tags = local.ih_agents_tags
}

resource "aws_iam_role_policy_attachment" "ih_agents_bedrock_access" {
  count = var.enable_ih_agents ? 1 : 0

  role       = aws_iam_role.ih_agents_task[0].name
  policy_arn = aws_iam_policy.ih_agents_bedrock_access[0].arn
}

# -----------------------------------------------------------------------------
# IAM Policy: Bedrock Agent Creation
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "ih_agents_bedrock_creation" {
  count = var.enable_ih_agents ? 1 : 0

  statement {
    sid    = "BedrockAgentActions"
    effect = "Allow"
    actions = [
      "bedrock:CreateAgent",
      "bedrock:PrepareAgent",
      "bedrock:GetAgent",
      "bedrock:CreateAgentAlias",
      "bedrock:InvokeAgent"
    ]
    resources = ["*"]
  }

  statement {
    sid       = "BedrockCreateServiceLinkedRole"
    effect    = "Allow"
    actions   = ["iam:CreateServiceLinkedRole"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "iam:AWSServiceName"
      values   = ["bedrock.amazonaws.com"]
    }
  }

  statement {
    sid       = "BedrockPassRole"
    effect    = "Allow"
    actions   = ["iam:PassRole"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["bedrock.amazonaws.com"]
    }
  }

  statement {
    sid    = "BedrockRoleManagement"
    effect = "Allow"
    actions = [
      "iam:CreateRole",
      "iam:PutRolePolicy"
    ]
    resources = [
      "arn:aws:iam::${local.ih_agents_account_id}:role/CommonRuntime_*"
    ]
  }
}

resource "aws_iam_policy" "ih_agents_bedrock_creation" {
  count = var.enable_ih_agents ? 1 : 0

  name        = "${local.ih_agents_name_prefix}-bedrock-creation"
  description = "Allow IH-Agents to create and manage Bedrock agents"
  policy      = data.aws_iam_policy_document.ih_agents_bedrock_creation[0].json

  tags = local.ih_agents_tags
}

resource "aws_iam_role_policy_attachment" "ih_agents_bedrock_creation" {
  count = var.enable_ih_agents ? 1 : 0

  role       = aws_iam_role.ih_agents_task[0].name
  policy_arn = aws_iam_policy.ih_agents_bedrock_creation[0].arn
}

# -----------------------------------------------------------------------------
# IAM Policy: Agent Deployment (Models, S3, Lambda, ECR, CodeBuild, IAM, Logs)
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "ih_agents_deployment" {
  count = var.enable_ih_agents ? 1 : 0

  statement {
    sid    = "BedrockInvokeModel"
    effect = "Allow"
    actions = [
      "bedrock:InvokeModel",
      "bedrock:InvokeModelWithResponseStream"
    ]
    resources = ["*"]
  }

  statement {
    sid    = "S3ArtifactsBucket"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObject",
      "s3:DeleteObject",
      "s3:ListBucket"
    ]
    resources = [
      "arn:aws:s3:::${local.ih_agents_artifacts_bucket}",
      "arn:aws:s3:::${local.ih_agents_artifacts_bucket}/*"
    ]
  }

  statement {
    sid    = "LambdaManagement"
    effect = "Allow"
    actions = [
      "lambda:CreateFunction",
      "lambda:UpdateFunctionCode",
      "lambda:UpdateFunctionConfiguration",
      "lambda:GetFunction",
      "lambda:GetFunctionConfiguration",
      "lambda:GetFunctionUrlConfig",
      "lambda:CreateFunctionUrlConfig",
      "lambda:PublishVersion",
      "lambda:ListVersionsByFunction",
      "lambda:UpdateFunctionUrlConfig",
      "lambda:DeleteFunctionUrlConfig",
      "lambda:AddPermission",
      "lambda:RemovePermission",
      "lambda:GetPolicy",
      "lambda:DeleteFunction"
    ]
    resources = ["*"]
  }

  statement {
    sid    = "ECRAndCodeBuild"
    effect = "Allow"
    actions = [
      "ecr:DescribeRepositories",
      "ecr:CreateRepository",
      "ecr:GetAuthorizationToken",
      "ecr:PutImage",
      "ecr:BatchUploadLayerPart",
      "ecr:BatchCheckLayerAvailability",
      "ecr:GetDownloadUrlForLayer",
      "ecr:BatchGetImage",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:TagResource",
      "ecr:PutLifecyclePolicy",
      "ecr:DescribeImages",
      "ecr:ListImages",
      "codebuild:StartBuild",
      "codebuild:BatchGetBuilds"
    ]
    resources = ["*"]
  }

  statement {
    sid    = "LambdaExecutionRole"
    effect = "Allow"
    actions = [
      "iam:GetRole",
      "iam:CreateRole",
      "iam:AttachRolePolicy",
      "iam:PutRolePolicy",
      "iam:PassRole"
    ]
    resources = [
      "arn:aws:iam::${local.ih_agents_account_id}:role/lambdaExecutionRole"
    ]
  }

  statement {
    sid    = "CloudWatchLogs"
    effect = "Allow"
    actions = [
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:PutLogEvents",
      "logs:DescribeLogGroups"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "ih_agents_deployment" {
  count = var.enable_ih_agents ? 1 : 0

  name        = "${local.ih_agents_name_prefix}-deployment"
  description = "Allow IH-Agents to deploy agents (invoke models, manage Lambda, ECR, S3, IAM)"
  policy      = data.aws_iam_policy_document.ih_agents_deployment[0].json

  tags = local.ih_agents_tags
}

resource "aws_iam_role_policy_attachment" "ih_agents_deployment" {
  count = var.enable_ih_agents ? 1 : 0

  role       = aws_iam_role.ih_agents_task[0].name
  policy_arn = aws_iam_policy.ih_agents_deployment[0].arn
}

# -----------------------------------------------------------------------------
# AWS Managed Policy Attachments
# -----------------------------------------------------------------------------
resource "aws_iam_role_policy_attachment" "ih_agents_bedrock_limited_access" {
  count = var.enable_ih_agents ? 1 : 0

  role       = aws_iam_role.ih_agents_task[0].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonBedrockLimitedAccess"
}

resource "aws_iam_role_policy_attachment" "ih_agents_secrets_manager_read_only" {
  count = var.enable_ih_agents ? 1 : 0

  role       = aws_iam_role.ih_agents_task[0].name
  policy_arn = "arn:aws:iam::aws:policy/AWSSecretsManagerClientReadOnlyAccess"
}

# -----------------------------------------------------------------------------
# Security Group: ih-agents ALB (public-facing)
# -----------------------------------------------------------------------------
resource "aws_security_group" "ih_agents_alb" {
  count = var.enable_ih_agents ? 1 : 0

  name        = "${local.ih_agents_name_prefix}-alb-sg"
  description = "Public ingress to the ih-agents ALB"
  vpc_id      = local.ih_agents_vpc_id

  tags = local.ih_agents_tags
}

resource "aws_security_group_rule" "ih_agents_alb_https_in" {
  count = var.enable_ih_agents ? 1 : 0

  type              = "ingress"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = var.ih_agents_alb_ingress_cidr_blocks
  security_group_id = aws_security_group.ih_agents_alb[0].id
  description       = "Public HTTPS"
}

resource "aws_security_group_rule" "ih_agents_alb_http_in" {
  count = var.enable_ih_agents ? 1 : 0

  type              = "ingress"
  from_port         = 80
  to_port           = 80
  protocol          = "tcp"
  cidr_blocks       = var.ih_agents_alb_ingress_cidr_blocks
  security_group_id = aws_security_group.ih_agents_alb[0].id
  description       = "Public HTTP (redirected to HTTPS)"
}

resource "aws_security_group_rule" "ih_agents_alb_egress_to_tasks" {
  count = var.enable_ih_agents ? 1 : 0

  type                     = "egress"
  from_port                = 0
  to_port                  = 65535
  protocol                 = "tcp"
  source_security_group_id = aws_security_group.ih_agents_tasks[0].id
  security_group_id        = aws_security_group.ih_agents_alb[0].id
  description              = "TCP egress to ih-agents tasks for health checks and traffic"
}

# Additional egress rule using VPC CIDR for reliable health checks.
# The security-group reference above should suffice, but CIDR-based egress
# ensures ALB can always reach Fargate task ENIs regardless of SG evaluation timing.
resource "aws_security_group_rule" "ih_agents_alb_egress_to_vpc" {
  count = var.enable_ih_agents ? 1 : 0

  type              = "egress"
  from_port         = 0
  to_port           = 65535
  protocol          = "tcp"
  cidr_blocks       = [data.aws_vpc.ih_agents[0].cidr_block]
  security_group_id = aws_security_group.ih_agents_alb[0].id
  description       = "TCP egress to VPC CIDR for health checks to Fargate task ENIs"
}

# -----------------------------------------------------------------------------
# Security Group: ih-agent tasks
# Ingress only from the ih-agents ALB. Egress unrestricted for ECR, CloudWatch,
# and external API calls.
# -----------------------------------------------------------------------------
resource "aws_security_group" "ih_agents_tasks" {
  count = var.enable_ih_agents ? 1 : 0

  name        = "${local.ih_agents_name_prefix}-tasks-sg"
  description = "IH-Agents Fargate tasks: ingress from ALB only, egress all"
  vpc_id      = local.ih_agents_vpc_id

  tags = local.ih_agents_tags
}

resource "aws_security_group_rule" "ih_agents_tasks_from_alb" {
  count = var.enable_ih_agents ? 1 : 0

  type                     = "ingress"
  from_port                = 0
  to_port                  = 65535
  protocol                 = "tcp"
  security_group_id        = aws_security_group.ih_agents_tasks[0].id
  source_security_group_id = aws_security_group.ih_agents_alb[0].id
  description              = "All TCP from ih-agents ALB (per-agent port enforced by target group)"
}

resource "aws_security_group_rule" "ih_agents_tasks_egress_https" {
  count = var.enable_ih_agents ? 1 : 0

  type              = "egress"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  security_group_id = aws_security_group.ih_agents_tasks[0].id
  description       = "HTTPS egress for ECR pull, CloudWatch logs, and external APIs"
}

# -----------------------------------------------------------------------------
# Application Load Balancer (shared by every ih-agent in this env)
# -----------------------------------------------------------------------------
resource "aws_lb" "ih_agents" {
  count = var.enable_ih_agents ? 1 : 0

  name               = "${local.ih_agents_name_prefix}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.ih_agents_alb[0].id]
  subnets            = local.ih_agents_public_subnet_ids
  idle_timeout       = 600

  dynamic "access_logs" {
    for_each = var.ih_agents_enable_access_logs ? [1] : []
    content {
      bucket  = var.ih_agents_access_logs_bucket
      prefix  = var.ih_agents_access_logs_prefix != "" ? var.ih_agents_access_logs_prefix : "ih-agents/${var.environment_name}"
      enabled = true
    }
  }

  tags = local.ih_agents_tags
}

# HTTP→HTTPS redirect
resource "aws_lb_listener" "ih_agents_http_redirect" {
  count = var.enable_ih_agents ? 1 : 0

  load_balancer_arn = aws_lb.ih_agents[0].arn
  port              = 80
  protocol          = "HTTP"

  # Security Headers (applied to all responses including redirects)
  routing_http_response_strict_transport_security_header_value = var.strict_transport_security_header
  routing_http_response_x_content_type_options_header_value    = var.x_content_type_options_header
  routing_http_response_x_frame_options_header_value           = var.x_frame_options_header
  routing_http_response_server_enabled                         = var.server_header_enabled

  # CSP - only set if a value is provided (empty string = skip)
  routing_http_response_content_security_policy_header_value = var.content_security_policy_header != "" ? var.content_security_policy_header : null

  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }

  tags = local.ih_agents_tags
}

# HTTPS listener with a default 404 fixed-response. Per-agent rules are added
# by the deployment pipeline.
resource "aws_lb_listener" "ih_agents_https" {
  count = var.enable_ih_agents ? 1 : 0

  load_balancer_arn = aws_lb.ih_agents[0].arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = var.ih_agents_acm_certificate_arn

  # Security Headers (applied to all responses including 4XX/5XX)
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
      message_body = "Unknown ih-agent host"
      status_code  = "404"
    }
  }

  tags = local.ih_agents_tags

  lifecycle {
    precondition {
      condition     = var.ih_agents_acm_certificate_arn != ""
      error_message = "ih_agents_acm_certificate_arn must be set when enable_ih_agents is true."
    }
  }
}

# =============================================================================
# S3 Bucket for IH-Agents Artifacts (Skipped, by now it is created and shared with canvas)
# =============================================================================

# =============================================================================
# SSM Outputs — read by the deployment pipeline at deploy time
# =============================================================================

resource "aws_ssm_parameter" "ih_agents_cluster_arn" {
  count = var.enable_ih_agents ? 1 : 0

  name        = "${local.ih_agents_ssm_prefix}/cluster_arn"
  type        = "String"
  value       = aws_ecs_cluster.ih_agents[0].arn
  description = "ARN of the ih-agents ECS cluster"
  overwrite   = true

  tags = local.ih_agents_tags
}

resource "aws_ssm_parameter" "ih_agents_cluster_name" {
  count = var.enable_ih_agents ? 1 : 0

  name        = "${local.ih_agents_ssm_prefix}/cluster_name"
  type        = "String"
  value       = aws_ecs_cluster.ih_agents[0].name
  description = "Name of the ih-agents ECS cluster"
  overwrite   = true

  tags = local.ih_agents_tags
}

resource "aws_ssm_parameter" "ih_agents_task_execution_role_arn" {
  count = var.enable_ih_agents ? 1 : 0

  name        = "${local.ih_agents_ssm_prefix}/task_execution_role_arn"
  type        = "String"
  value       = aws_iam_role.ih_agents_task_execution[0].arn
  description = "ARN of the ECS task-execution role used by every ih-agent task"
  overwrite   = true

  tags = local.ih_agents_tags
}

resource "aws_ssm_parameter" "ih_agents_task_role_arn" {
  count = var.enable_ih_agents ? 1 : 0

  name        = "${local.ih_agents_ssm_prefix}/task_role_arn"
  type        = "String"
  value       = aws_iam_role.ih_agents_task[0].arn
  description = "ARN of the shared ih-agents task role (Bedrock, Lambda, ECR, S3, IAM permissions)"
  overwrite   = true

  tags = local.ih_agents_tags
}

resource "aws_ssm_parameter" "ih_agents_private_subnet_ids" {
  count = var.enable_ih_agents ? 1 : 0

  name        = "${local.ih_agents_ssm_prefix}/private_subnet_ids"
  type        = "String"
  value       = data.aws_ssm_parameter.ih_agents_private_subnet_ids[0].value
  description = "Comma-separated private subnet IDs where ih-agent tasks run"
  overwrite   = true

  tags = local.ih_agents_tags
}

resource "aws_ssm_parameter" "ih_agents_task_security_group_id" {
  count = var.enable_ih_agents ? 1 : 0

  name        = "${local.ih_agents_ssm_prefix}/task_security_group_id"
  type        = "String"
  value       = aws_security_group.ih_agents_tasks[0].id
  description = "Security group ID assigned to ih-agent task ENIs"
  overwrite   = true

  tags = local.ih_agents_tags
}

resource "aws_ssm_parameter" "ih_agents_alb_arn" {
  count = var.enable_ih_agents ? 1 : 0

  name        = "${local.ih_agents_ssm_prefix}/alb_arn"
  type        = "String"
  value       = aws_lb.ih_agents[0].arn
  description = "ARN of the ih-agents ALB"
  overwrite   = true

  tags = local.ih_agents_tags
}

resource "aws_ssm_parameter" "ih_agents_alb_dns_name" {
  count = var.enable_ih_agents ? 1 : 0

  name        = "${local.ih_agents_ssm_prefix}/alb_dns_name"
  type        = "String"
  value       = aws_lb.ih_agents[0].dns_name
  description = "DNS name of the ih-agents ALB (for Route53 records)"
  overwrite   = true

  tags = local.ih_agents_tags
}

resource "aws_ssm_parameter" "ih_agents_alb_https_listener_arn" {
  count = var.enable_ih_agents ? 1 : 0

  name        = "${local.ih_agents_ssm_prefix}/alb_https_listener_arn"
  type        = "String"
  value       = aws_lb_listener.ih_agents_https[0].arn
  description = "ARN of the HTTPS listener on the ih-agents ALB - pipelines add per-agent rules"
  overwrite   = true

  tags = local.ih_agents_tags
}

resource "aws_ssm_parameter" "ih_agents_log_group_name" {
  count = var.enable_ih_agents ? 1 : 0

  name        = "${local.ih_agents_ssm_prefix}/log_group_name"
  type        = "String"
  value       = aws_cloudwatch_log_group.ih_agents[0].name
  description = "Shared CloudWatch log group for ih-agents"
  overwrite   = true

  tags = local.ih_agents_tags
}

resource "aws_ssm_parameter" "ih_agents_base_domain" {
  count = var.enable_ih_agents ? 1 : 0

  name        = "${local.ih_agents_ssm_prefix}/base_domain"
  type        = "String"
  value       = local.ih_agents_base_domain
  description = "Base domain for ih-agent host names"
  overwrite   = true

  tags = local.ih_agents_tags
}