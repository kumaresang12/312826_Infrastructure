# =============================================================================
# SRE ECS Cluster - Shared Infrastructure
# =============================================================================
# Shared ECS Fargate infrastructure for SRE utility applications.
# This file contains resources shared across multiple applications:
#   - VPC + subnets + NAT gateway
#   - Application Load Balancer with OIDC authentication
#   - ECS Fargate cluster
#   - Shared KMS key for log encryption
#   - Task execution role (shared by all apps)
#
# Individual applications (dashboard, etc.) define their own:
#   - Task definitions and services
#   - Task roles (with app-specific permissions)
#   - Target groups and listener rules
#   - CloudWatch log groups
# =============================================================================

# -----------------------------------------------------------------------------
# Variables - Shared Infrastructure
# -----------------------------------------------------------------------------

variable "sre_ecs_vpc_cidr" {
  description = "CIDR block for the SRE ECS VPC."
  type        = string
  default     = "10.50.0.0/16"
}

variable "sre_ecs_log_retention_days" {
  description = "CloudWatch log retention for SRE ECS resources (minimum 365 for compliance)."
  type        = number
  default     = 365

  validation {
    condition     = var.sre_ecs_log_retention_days >= 365
    error_message = "Log retention must be at least 365 days for compliance."
  }
}

variable "sre_ecs_acm_certificate_arn" {
  description = "ACM certificate ARN for HTTPS on the ALB. Required for security compliance."
  type        = string

  validation {
    condition     = var.sre_ecs_acm_certificate_arn != ""
    error_message = "An ACM certificate ARN is required. HTTPS is mandatory for security compliance."
  }
}

# -----------------------------------------------------------------------------
# Variables - OIDC Authentication (Keycloak) - Shared
# -----------------------------------------------------------------------------

variable "sre_ecs_oidc_enabled" {
  description = "Enable OIDC authentication via Keycloak on the ALB."
  type        = bool
  default     = true
}

variable "sre_ecs_oidc_issuer" {
  description = "Keycloak OIDC issuer URL (e.g., https://keycloak.example.com/realms/myrealm)."
  type        = string
  default     = ""
}

variable "sre_ecs_oidc_authorization_endpoint" {
  description = "Keycloak authorization endpoint URL. If empty, defaults to {issuer}/protocol/openid-connect/auth."
  type        = string
  default     = ""
}

variable "sre_ecs_oidc_token_endpoint" {
  description = "Keycloak token endpoint URL. If empty, defaults to {issuer}/protocol/openid-connect/token."
  type        = string
  default     = ""
}

variable "sre_ecs_oidc_user_info_endpoint" {
  description = "Keycloak user info endpoint URL. If empty, defaults to {issuer}/protocol/openid-connect/userinfo."
  type        = string
  default     = ""
}

variable "sre_ecs_oidc_client_id" {
  description = "OIDC client ID registered in Keycloak."
  type        = string
  default     = ""
}

variable "sre_ecs_oidc_client_secret" {
  description = "OIDC client secret for the Keycloak client. Store securely (e.g., via Secrets Manager)."
  type        = string
  default     = ""
  sensitive   = true
}

variable "sre_ecs_oidc_scope" {
  description = "OIDC scopes to request (space-separated). Include 'openid' at minimum."
  type        = string
  default     = "openid profile email"
}

variable "sre_ecs_oidc_session_cookie_name" {
  description = "Name of the session cookie set by ALB for OIDC."
  type        = string
  default     = "AWSELBAuthSessionCookie"
}

variable "sre_ecs_oidc_session_timeout" {
  description = "Session timeout in seconds for OIDC authentication (max 604800 = 7 days)."
  type        = number
  default     = 3600 # 1 hour
}

# -----------------------------------------------------------------------------
# Locals - Shared Infrastructure
# -----------------------------------------------------------------------------

locals {
  dashboard_name = "${var.project_name}-dashboard"
  dashboard_tags = merge(local.common_tags, {
    Component   = "dashboard"
    Name        = local.dashboard_name
  })

  # OIDC endpoints - use defaults if not explicitly provided
  sre_ecs_oidc_authorization_endpoint = var.sre_ecs_oidc_authorization_endpoint != "" ? var.sre_ecs_oidc_authorization_endpoint : "${var.sre_ecs_oidc_issuer}/protocol/openid-connect/auth"
  sre_ecs_oidc_token_endpoint         = var.sre_ecs_oidc_token_endpoint != "" ? var.sre_ecs_oidc_token_endpoint : "${var.sre_ecs_oidc_issuer}/protocol/openid-connect/token"
  sre_ecs_oidc_user_info_endpoint     = var.sre_ecs_oidc_user_info_endpoint != "" ? var.sre_ecs_oidc_user_info_endpoint : "${var.sre_ecs_oidc_issuer}/protocol/openid-connect/userinfo"
  sre_ecs_oidc_enabled                = var.sre_ecs_oidc_enabled && var.sre_ecs_oidc_issuer != "" && var.sre_ecs_oidc_client_id != "" && var.sre_ecs_oidc_client_secret != ""
}

data "aws_availability_zones" "dashboard" {
  state = "available"
}

# -----------------------------------------------------------------------------
# VPC + Subnets + IGW
# -----------------------------------------------------------------------------

resource "aws_vpc" "dashboard" {
  cidr_block           = var.sre_ecs_vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(local.dashboard_tags, { Name = "${local.dashboard_name}-vpc" })
}

# -----------------------------------------------------------------------------
# VPC Flow Logs
# -----------------------------------------------------------------------------

resource "aws_cloudwatch_log_group" "dashboard_vpc_flow_logs" {
  name              = "/aws/vpc/${local.dashboard_name}-flow-logs"
  retention_in_days = var.sre_ecs_log_retention_days
  kms_key_id        = aws_kms_key.dashboard_logs.arn
  tags              = local.dashboard_tags
}

resource "aws_iam_role" "dashboard_vpc_flow_logs" {
  name = "${local.dashboard_name}-vpc-flow-logs"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "vpc-flow-logs.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = local.dashboard_tags
}

resource "aws_iam_role_policy" "dashboard_vpc_flow_logs" {
  name = "vpc-flow-logs-write"
  role = aws_iam_role.dashboard_vpc_flow_logs.id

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
      Resource = "${aws_cloudwatch_log_group.dashboard_vpc_flow_logs.arn}:*"
    }]
  })
}

resource "aws_flow_log" "dashboard" {
  vpc_id                   = aws_vpc.dashboard.id
  traffic_type             = "ALL"
  log_destination_type     = "cloud-watch-logs"
  log_destination          = aws_cloudwatch_log_group.dashboard_vpc_flow_logs.arn
  iam_role_arn             = aws_iam_role.dashboard_vpc_flow_logs.arn
  max_aggregation_interval = 60

  tags = merge(local.dashboard_tags, { Name = "${local.dashboard_name}-flow-log" })
}

# -----------------------------------------------------------------------------
# Default Security Group (restrict all traffic)
# -----------------------------------------------------------------------------

resource "aws_default_security_group" "dashboard" {
  vpc_id = aws_vpc.dashboard.id

  # No ingress or egress rules — all traffic blocked by default
  tags = merge(local.dashboard_tags, { Name = "${local.dashboard_name}-default-sg-restricted" })
}

resource "aws_internet_gateway" "dashboard" {
  vpc_id = aws_vpc.dashboard.id
  tags   = merge(local.dashboard_tags, { Name = "${local.dashboard_name}-igw" })
}

resource "aws_subnet" "dashboard_public" {
  count                   = 2
  vpc_id                  = aws_vpc.dashboard.id
  cidr_block              = cidrsubnet(var.sre_ecs_vpc_cidr, 8, count.index)
  availability_zone       = data.aws_availability_zones.dashboard.names[count.index]
  map_public_ip_on_launch = false

  tags = merge(local.dashboard_tags, {
    Name = "${local.dashboard_name}-public-${count.index}"
    Tier = "public"
  })
}

resource "aws_route_table" "dashboard_public" {
  vpc_id = aws_vpc.dashboard.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.dashboard.id
  }

  tags = merge(local.dashboard_tags, { Name = "${local.dashboard_name}-public-rt" })
}

resource "aws_route_table_association" "dashboard_public" {
  count          = 2
  subnet_id      = aws_subnet.dashboard_public[count.index].id
  route_table_id = aws_route_table.dashboard_public.id
}

# -----------------------------------------------------------------------------
# Private Subnets + NAT Gateway (for ECS tasks)
# -----------------------------------------------------------------------------

resource "aws_eip" "dashboard_nat" {
  domain = "vpc"
  tags   = merge(local.dashboard_tags, { Name = "${local.dashboard_name}-nat-eip" })
}

resource "aws_nat_gateway" "dashboard" {
  allocation_id = aws_eip.dashboard_nat.id
  subnet_id     = aws_subnet.dashboard_public[0].id

  tags = merge(local.dashboard_tags, { Name = "${local.dashboard_name}-nat" })

  depends_on = [aws_internet_gateway.dashboard]
}

resource "aws_subnet" "dashboard_private" {
  count                   = 2
  vpc_id                  = aws_vpc.dashboard.id
  cidr_block              = cidrsubnet(var.sre_ecs_vpc_cidr, 8, count.index + 10) # Offset to avoid overlap
  availability_zone       = data.aws_availability_zones.dashboard.names[count.index]
  map_public_ip_on_launch = false

  tags = merge(local.dashboard_tags, {
    Name = "${local.dashboard_name}-private-${count.index}"
    Tier = "private"
  })
}

resource "aws_route_table" "dashboard_private" {
  vpc_id = aws_vpc.dashboard.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.dashboard.id
  }

  tags = merge(local.dashboard_tags, { Name = "${local.dashboard_name}-private-rt" })
}

resource "aws_route_table_association" "dashboard_private" {
  count          = 2
  subnet_id      = aws_subnet.dashboard_private[count.index].id
  route_table_id = aws_route_table.dashboard_private.id
}

# -----------------------------------------------------------------------------
# Security Groups - ALB
# -----------------------------------------------------------------------------

resource "aws_security_group" "dashboard_alb" {
  name        = "${local.dashboard_name}-alb-sg"
  description = "Ingress for the dashboard ALB"
  vpc_id      = aws_vpc.dashboard.id

  ingress {
    description = "HTTP from anywhere (redirects to HTTPS)"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTPS from anywhere"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Egress to private subnets for ECS tasks (all ephemeral ports)
  egress {
    description = "To ECS tasks in private subnets"
    from_port   = 1024
    to_port     = 65535
    protocol    = "tcp"
    cidr_blocks = [for s in aws_subnet.dashboard_private : s.cidr_block]
  }

  # Required for ALB OIDC authentication to communicate with Keycloak IdP
  egress {
    description = "HTTPS to Keycloak IdP for OIDC authentication"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.dashboard_tags, { Name = "${local.dashboard_name}-alb-sg" })
}

# -----------------------------------------------------------------------------
# Application Load Balancer
# -----------------------------------------------------------------------------

resource "aws_lb" "dashboard" {
  name               = local.dashboard_name
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.dashboard_alb.id]
  subnets            = aws_subnet.dashboard_public[*].id

  tags = local.dashboard_tags
}

# -----------------------------------------------------------------------------
# ALB Listeners
# -----------------------------------------------------------------------------

resource "aws_lb_listener" "dashboard_http" {
  load_balancer_arn = aws_lb.dashboard.arn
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

  tags = local.dashboard_tags
}

resource "aws_lb_listener" "dashboard_https" {
  load_balancer_arn = aws_lb.dashboard.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = var.sre_ecs_acm_certificate_arn

  # Default action: return 404 for unmatched paths
  # Individual applications add their own listener rules with path patterns
  default_action {
    type = "fixed-response"

    fixed_response {
      content_type = "text/html"
      message_body = "<html><h1>SRE Utilities</h1><a href=\"/dashboard\">Dashboard</a><br/><a href=\"/healthstatus\">Health Status</a></html>"
      status_code  = "200"
    }
  }

  tags = local.dashboard_tags
}

# -----------------------------------------------------------------------------
# KMS Key for CloudWatch Logs Encryption
# -----------------------------------------------------------------------------

resource "aws_kms_key" "dashboard_logs" {
  description             = "KMS key for ${local.dashboard_name} CloudWatch log encryption"
  deletion_window_in_days = 30
  enable_key_rotation     = true

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "Enable IAM User Permissions"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid    = "Allow CloudWatch Logs"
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

  tags = local.dashboard_tags
}

resource "aws_kms_alias" "dashboard_logs" {
  name          = "alias/${local.dashboard_name}-logs"
  target_key_id = aws_kms_key.dashboard_logs.key_id
}

# -----------------------------------------------------------------------------
# ECS Cluster
# -----------------------------------------------------------------------------

resource "aws_ecs_cluster" "dashboard" {
  name = local.dashboard_name

  setting {
    name  = "containerInsights"
    value = "enabled"
  }

  tags = local.dashboard_tags
}

resource "aws_ecs_cluster_capacity_providers" "dashboard" {
  cluster_name       = aws_ecs_cluster.dashboard.name
  capacity_providers = ["FARGATE", "FARGATE_SPOT"]

  default_capacity_provider_strategy {
    capacity_provider = "FARGATE"
    weight            = 1
    base              = 1
  }
}

# -----------------------------------------------------------------------------
# IAM - Shared Task Execution Role (ECR pull, log writes)
# -----------------------------------------------------------------------------

resource "aws_iam_role" "dashboard_task_execution" {
  name = "${local.dashboard_name}-task-execution"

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

resource "aws_iam_role_policy_attachment" "dashboard_task_execution_managed" {
  role       = aws_iam_role.dashboard_task_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# -----------------------------------------------------------------------------
# Outputs - Shared Infrastructure
# -----------------------------------------------------------------------------

output "sre_ecs_cluster_name" {
  description = "Name of the SRE ECS cluster."
  value       = aws_ecs_cluster.dashboard.name
}

output "sre_ecs_cluster_arn" {
  description = "ARN of the SRE ECS cluster."
  value       = aws_ecs_cluster.dashboard.arn
}

output "sre_ecs_alb_dns_name" {
  description = "DNS name of the SRE ECS ALB."
  value       = aws_lb.dashboard.dns_name
}

output "sre_ecs_alb_arn" {
  description = "ARN of the SRE ECS ALB."
  value       = aws_lb.dashboard.arn
}

output "sre_ecs_https_listener_arn" {
  description = "ARN of the HTTPS listener for adding application rules."
  value       = aws_lb_listener.dashboard_https.arn
}

output "sre_ecs_vpc_id" {
  description = "ID of the SRE ECS VPC."
  value       = aws_vpc.dashboard.id
}

output "sre_ecs_private_subnet_ids" {
  description = "IDs of the private subnets for ECS tasks."
  value       = aws_subnet.dashboard_private[*].id
}

output "sre_ecs_alb_security_group_id" {
  description = "ID of the ALB security group (for task SG ingress rules)."
  value       = aws_security_group.dashboard_alb.id
}

output "sre_ecs_task_execution_role_arn" {
  description = "ARN of the shared task execution role."
  value       = aws_iam_role.dashboard_task_execution.arn
}

output "sre_ecs_kms_key_arn" {
  description = "ARN of the KMS key for log encryption."
  value       = aws_kms_key.dashboard_logs.arn
}

output "sre_ecs_oidc_enabled" {
  description = "Whether OIDC authentication is enabled on the ALB."
  value       = local.sre_ecs_oidc_enabled
  sensitive   = true
}

output "sre_ecs_oidc_callback_url" {
  description = "OIDC callback URL to configure in Keycloak client (redirect URI)."
  value       = local.sre_ecs_oidc_enabled ? "https://${aws_lb.dashboard.dns_name}/oauth2/idpresponse" : "(OIDC not enabled)"
  sensitive   = true
}
