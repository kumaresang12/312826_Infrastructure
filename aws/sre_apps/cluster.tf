# =============================================================================
# SRE Apps - Shared Cluster Infrastructure
# =============================================================================
# VPC, networking, ALB (listeners only), ECS cluster, KMS, task execution role.
#
# Application-specific resources live in the deploy-sre-app GitHub Actions
# workflow — nothing in this file should need to change per-application.
# =============================================================================

# -----------------------------------------------------------------------------
# VPC
# -----------------------------------------------------------------------------

resource "aws_vpc" "sre_apps" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(local.common_tags, { Name = "${local.cluster_name}-vpc" })
}

resource "aws_default_security_group" "sre_apps" {
  vpc_id = aws_vpc.sre_apps.id

  # No ingress or egress rules — deny all by default.
  tags = merge(local.common_tags, { Name = "${local.cluster_name}-default-sg-restricted" })
}

# -----------------------------------------------------------------------------
# VPC Flow Logs
# -----------------------------------------------------------------------------

resource "aws_cloudwatch_log_group" "vpc_flow_logs" {
  name              = "/aws/vpc/${local.cluster_name}-flow-logs"
  retention_in_days = var.log_retention_days
  kms_key_id        = aws_kms_key.logs.arn
  tags              = local.common_tags
}

resource "aws_iam_role" "vpc_flow_logs" {
  name = "${local.cluster_name}-vpc-flow-logs"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "vpc-flow-logs.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = local.common_tags
}

resource "aws_iam_role_policy" "vpc_flow_logs" {
  name = "vpc-flow-logs-write"
  role = aws_iam_role.vpc_flow_logs.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "logs:CreateLogStream",
        "logs:PutLogEvents",
        "logs:DescribeLogGroups",
        "logs:DescribeLogStreams"
      ]
      Resource = "${aws_cloudwatch_log_group.vpc_flow_logs.arn}:*"
    }]
  })
}

resource "aws_flow_log" "sre_apps" {
  vpc_id                   = aws_vpc.sre_apps.id
  traffic_type             = "ALL"
  log_destination_type     = "cloud-watch-logs"
  log_destination          = aws_cloudwatch_log_group.vpc_flow_logs.arn
  iam_role_arn             = aws_iam_role.vpc_flow_logs.arn
  max_aggregation_interval = 60

  tags = merge(local.common_tags, { Name = "${local.cluster_name}-flow-log" })
}

# -----------------------------------------------------------------------------
# Internet Gateway + Public Subnets
# -----------------------------------------------------------------------------

resource "aws_internet_gateway" "sre_apps" {
  vpc_id = aws_vpc.sre_apps.id
  tags   = merge(local.common_tags, { Name = "${local.cluster_name}-igw" })
}

resource "aws_subnet" "public" {
  count                   = 2
  vpc_id                  = aws_vpc.sre_apps.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, count.index)
  availability_zone       = data.aws_availability_zones.available.names[count.index]
  map_public_ip_on_launch = false

  tags = merge(local.common_tags, {
    Name = "${local.cluster_name}-public-${count.index}"
    Tier = "public"
  })
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.sre_apps.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.sre_apps.id
  }

  tags = merge(local.common_tags, { Name = "${local.cluster_name}-public-rt" })
}

resource "aws_route_table_association" "public" {
  count          = 2
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# -----------------------------------------------------------------------------
# Private Subnets + NAT Gateway (ECS tasks run here)
# -----------------------------------------------------------------------------

resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = merge(local.common_tags, { Name = "${local.cluster_name}-nat-eip" })

  # ec2:DescribeAddressesAttribute is not granted to github-actions-deploy
  # (role inline policy limit reached). Suppress the read-back error on plan.
  lifecycle {
    ignore_changes = [domain]
  }
}

resource "aws_nat_gateway" "sre_apps" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public[0].id

  tags       = merge(local.common_tags, { Name = "${local.cluster_name}-nat" })
  depends_on = [aws_internet_gateway.sre_apps]
}

resource "aws_subnet" "private" {
  count                   = 2
  vpc_id                  = aws_vpc.sre_apps.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, count.index + 10)
  availability_zone       = data.aws_availability_zones.available.names[count.index]
  map_public_ip_on_launch = false

  tags = merge(local.common_tags, {
    Name = "${local.cluster_name}-private-${count.index}"
    Tier = "private"
  })
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.sre_apps.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.sre_apps.id
  }

  tags = merge(local.common_tags, { Name = "${local.cluster_name}-private-rt" })
}

resource "aws_route_table_association" "private" {
  count          = 2
  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}

# -----------------------------------------------------------------------------
# KMS Key — CloudWatch log encryption (shared across all app log groups)
# -----------------------------------------------------------------------------

resource "aws_kms_key" "logs" {
  description             = "Encrypts CloudWatch logs for the ${local.cluster_name} ECS cluster"
  deletion_window_in_days = 30
  enable_key_rotation     = true

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "RootAccountFullAccess"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid    = "AllowCloudWatchLogs"
        Effect = "Allow"
        Principal = {
          Service = "logs.${data.aws_region.current.name}.amazonaws.com"
        }
        Action = [
          "kms:Encrypt*",
          "kms:Decrypt*",
          "kms:ReEncrypt*",
          "kms:GenerateDataKey*",
          "kms:Describe*"
        ]
        Resource = "*"
        Condition = {
          ArnLike = {
            "kms:EncryptionContext:aws:logs:arn" = "arn:aws:logs:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:log-group:*"
          }
        }
      }
    ]
  })

  tags = local.common_tags
}

resource "aws_kms_alias" "logs" {
  name          = "alias/${local.cluster_name}-logs"
  target_key_id = aws_kms_key.logs.key_id
}

# -----------------------------------------------------------------------------
# Security Group — ALB
# -----------------------------------------------------------------------------

resource "aws_security_group" "alb" {
  name        = "${local.cluster_name}-alb-sg"
  description = "Controls traffic to and from the SRE Apps ALB"
  vpc_id      = aws_vpc.sre_apps.id

  # Port 80 ingress is intentionally omitted. The HTTP listener redirect is
  # kept in place for ALB-internal use but port 80 is not exposed at the SG
  # level — users must connect over HTTPS directly.
  ingress {
    description = "HTTPS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "To ECS tasks on any container port (task SG enforces per-app port restriction)"
    from_port   = 0
    to_port     = 65535
    protocol    = "tcp"
    cidr_blocks = [for s in aws_subnet.private : s.cidr_block]
  }

  # Needed for ALB OIDC authentication callbacks to Keycloak
  egress {
    description = "HTTPS to OIDC IdP"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.common_tags, { Name = "${local.cluster_name}-alb-sg" })
}

# -----------------------------------------------------------------------------
# Application Load Balancer
# -----------------------------------------------------------------------------

resource "aws_lb" "sre_apps" {
  name               = local.cluster_name
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = aws_subnet.public[*].id

  enable_deletion_protection = true
  drop_invalid_header_fields = true

  # Access logs can be enabled here if an S3 bucket is available
  # access_logs { bucket = "..." enabled = true }

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# ALB Listeners
# -----------------------------------------------------------------------------

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.sre_apps.arn
  port              = 80
  protocol          = "HTTP"

  # Security Headers
  routing_http_response_strict_transport_security_header_value = local.alb_security_headers.strict_transport_security
  routing_http_response_x_content_type_options_header_value    = local.alb_security_headers.x_content_type_options
  routing_http_response_x_frame_options_header_value           = local.alb_security_headers.x_frame_options
  routing_http_response_server_enabled                         = local.alb_security_headers.server_enabled
  routing_http_response_content_security_policy_header_value   = local.alb_security_headers.content_security_policy

  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }

  tags = local.common_tags
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.sre_apps.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = var.acm_certificate_arn

  # Security Headers
  routing_http_response_strict_transport_security_header_value = local.alb_security_headers.strict_transport_security
  routing_http_response_x_content_type_options_header_value    = local.alb_security_headers.x_content_type_options
  routing_http_response_x_frame_options_header_value           = local.alb_security_headers.x_frame_options
  routing_http_response_server_enabled                         = local.alb_security_headers.server_enabled
  routing_http_response_content_security_policy_header_value   = local.alb_security_headers.content_security_policy

  # Catch-all default: 404 for any unmatched path.
  # Individual apps register listener rules via the deploy workflow.
  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      message_body = "Not found"
      status_code  = "404"
    }
  }

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# ECS Fargate Cluster
# -----------------------------------------------------------------------------

resource "aws_ecs_cluster" "sre_apps" {
  name = local.cluster_name

  setting {
    name  = "containerInsights"
    value = "enabled"
  }

  tags = local.common_tags
}

resource "aws_ecs_cluster_capacity_providers" "sre_apps" {
  cluster_name       = aws_ecs_cluster.sre_apps.name
  capacity_providers = ["FARGATE", "FARGATE_SPOT"]

  default_capacity_provider_strategy {
    capacity_provider = "FARGATE"
    weight            = 1
    base              = 1
  }
}

# -----------------------------------------------------------------------------
# IAM — Shared Task Execution Role (ECR pull + CloudWatch log writes)
# -----------------------------------------------------------------------------

resource "aws_iam_role" "task_execution" {
  name = "${local.cluster_name}-task-execution"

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

resource "aws_iam_role_policy_attachment" "task_execution_managed" {
  role       = aws_iam_role.task_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# Allow the execution role to decrypt the KMS key so that CloudWatch Logs
# can accept encrypted log streams from ECS tasks.
resource "aws_iam_role_policy" "task_execution_kms" {
  name = "kms-logs-decrypt"
  role = aws_iam_role.task_execution.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "kms:Decrypt",
        "kms:GenerateDataKey"
      ]
      Resource = aws_kms_key.logs.arn
    }]
  })
}

# Allow the execution role to fetch SSM SecureString app secrets at container
# start (ECS secrets injection).  Scoped to /sre-apps/*/apps/*/secrets/*.
# The kms:Decrypt statement covers the default aws/ssm managed key.
resource "aws_iam_role_policy" "task_execution_ssm_secrets" {
  name = "ssm-app-secrets"
  role = aws_iam_role.task_execution.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "SSMGetAppSecrets"
        Effect = "Allow"
        Action = ["ssm:GetParameters"]
        Resource = "arn:aws:ssm:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:parameter/sre-apps/*/apps/*/secrets/*"
      },
      {
        Sid    = "KMSDecryptViaSSM"
        Effect = "Allow"
        Action = ["kms:Decrypt"]
        Resource = "*"
        Condition = {
          StringEquals = {
            "kms:ViaService" = "ssm.${data.aws_region.current.name}.amazonaws.com"
          }
        }
      }
    ]
  })
}

# =============================================================================
# GitHub Actions — ECS Deploy Role
# =============================================================================
# Scoped role for deploying applications to this ECS cluster from GitHub Actions.
# Narrower than github-actions-deploy (no Terraform state, VPC, or broad IAM access).
# Trust mirrors github-actions-ecr-push: any 312826_* repo, any branch/environment.

data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

resource "aws_iam_role" "github_actions_ecs_deploy" {
  name = "github-actions-ecs-deploy"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Federated = data.aws_iam_openid_connect_provider.github.arn
      }
      Action = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
        }
        StringLike = {
          "token.actions.githubusercontent.com:sub" = "repo:${var.github_org}/312826_*:*"
        }
      }
    }]
  })

  tags = local.common_tags
}

resource "aws_iam_role_policy" "github_actions_ecs_deploy" {
  name = "ecs-deploy"
  role = aws_iam_role.github_actions_ecs_deploy.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "SSMRead"
        Effect = "Allow"
        Action = [
          "ssm:GetParameter",
          "ssm:GetParameters",
          "ssm:GetParametersByPath"
        ]
        Resource = "arn:aws:ssm:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:parameter/*"
      },
      {
        Sid    = "CloudWatchLogs"
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:PutRetentionPolicy",
          "logs:DescribeLogGroups",
          "logs:AssociateKmsKey"
        ]
        Resource = "*"
      },
      {
        # ecs:RegisterTaskDefinition and ecs:DescribeTaskDefinition cannot be
        # scoped to a specific resource ARN — AWS requires Resource = "*".
        Sid    = "ECSTaskDefinition"
        Effect = "Allow"
        Action = [
          "ecs:RegisterTaskDefinition",
          "ecs:DescribeTaskDefinition",
          "ecs:DeregisterTaskDefinition"
        ]
        Resource = "*"
      },
      {
        Sid    = "ECSService"
        Effect = "Allow"
        Action = [
          "ecs:CreateService",
          "ecs:UpdateService",
          "ecs:DescribeServices",
          "ecs:DescribeClusters",
          "ecs:ListTasks",
          "ecs:DescribeTasks",
          "ecs:TagResource"
        ]
        Resource = [
          "arn:aws:ecs:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:cluster/${local.cluster_name}",
          "arn:aws:ecs:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:service/${local.cluster_name}/*"
        ]
      },
      {
        # Scoped to roles belonging to this cluster (task execution + per-app task roles).
        Sid    = "IAMPassRole"
        Effect = "Allow"
        Action = ["iam:PassRole"]
        Resource = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${local.cluster_name}-*"
      }
    ]
  })
}
