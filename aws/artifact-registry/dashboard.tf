# =============================================================================
# RIAI Deployment Dashboard
# =============================================================================
# A Streamlit dashboard that visualizes the deployment metadata stored in the
# artifacts S3 bucket (managed by main.tf). Co-located with artifact-registry
# because it's a global, singleton tool that reads from the same bucket.
#
# Resources created:
#   - Dedicated VPC + 2 public subnets + IGW + route table
#   - Security groups for ALB and ECS tasks
#   - Application Load Balancer (HTTP, optional HTTPS)
#   - ECS Fargate cluster + task definition + service
#   - CloudWatch log group
#   - Task execution role and task role (S3 read on artifacts bucket)
#
# The image is built and pushed by the `build-dashboard-image` job in
# .github/workflows/setup-artifact-registry.yml, which creates the ECR
# repository on demand. The task definition + ECS service are gated on
# `dashboard_image_tag` so the very first bootstrap (no image yet) succeeds.
# =============================================================================

# -----------------------------------------------------------------------------
# Variables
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

variable "dashboard_vpc_cidr" {
  description = "CIDR block for the dashboard VPC."
  type        = string
  default     = "10.50.0.0/16"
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

variable "dashboard_log_retention_days" {
  description = "CloudWatch log retention for the dashboard task (minimum 365 for compliance)."
  type        = number
  default     = 365

  validation {
    condition     = var.dashboard_log_retention_days >= 365
    error_message = "Log retention must be at least 365 days for compliance."
  }
}

variable "dashboard_acm_certificate_arn" {
  description = "ACM certificate ARN for HTTPS on the ALB. Required for security compliance."
  type        = string

  validation {
    condition     = var.dashboard_acm_certificate_arn != ""
    error_message = "An ACM certificate ARN is required. HTTPS is mandatory for security compliance."
  }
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

# -----------------------------------------------------------------------------
# Locals
# -----------------------------------------------------------------------------

locals {
  dashboard_name = "${var.project_name}-dashboard"
  dashboard_tags = merge(local.common_tags, {
    Component = "dashboard"
    Name      = local.dashboard_name
  })
  dashboard_service_enabled = var.dashboard_image_tag != "" && var.dashboard_image_repository != ""
}

data "aws_availability_zones" "dashboard" {
  state = "available"
}

# -----------------------------------------------------------------------------
# VPC + Subnets + IGW
# -----------------------------------------------------------------------------

resource "aws_vpc" "dashboard" {
  cidr_block           = var.dashboard_vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(local.dashboard_tags, { Name = "${local.dashboard_name}-vpc" })
}

# -----------------------------------------------------------------------------
# VPC Flow Logs
# -----------------------------------------------------------------------------

resource "aws_cloudwatch_log_group" "dashboard_vpc_flow_logs" {
  name              = "/aws/vpc/${local.dashboard_name}-flow-logs"
  retention_in_days = var.dashboard_log_retention_days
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
  cidr_block              = cidrsubnet(var.dashboard_vpc_cidr, 8, count.index)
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
# Private Subnets + VPC Endpoints (for ECS tasks)
# -----------------------------------------------------------------------------

resource "aws_subnet" "dashboard_private" {
  count                   = 2
  vpc_id                  = aws_vpc.dashboard.id
  cidr_block              = cidrsubnet(var.dashboard_vpc_cidr, 8, count.index + 10) # Offset to avoid overlap
  availability_zone       = data.aws_availability_zones.dashboard.names[count.index]
  map_public_ip_on_launch = false

  tags = merge(local.dashboard_tags, {
    Name = "${local.dashboard_name}-private-${count.index}"
    Tier = "private"
  })
}

resource "aws_route_table" "dashboard_private" {
  vpc_id = aws_vpc.dashboard.id

  # No default route - egress handled via VPC endpoints

  tags = merge(local.dashboard_tags, { Name = "${local.dashboard_name}-private-rt" })
}

resource "aws_route_table_association" "dashboard_private" {
  count          = 2
  subnet_id      = aws_subnet.dashboard_private[count.index].id
  route_table_id = aws_route_table.dashboard_private.id
}

# -----------------------------------------------------------------------------
# VPC Endpoints (replace NAT Gateway for AWS service access)
# -----------------------------------------------------------------------------

# Security group for interface endpoints
resource "aws_security_group" "dashboard_vpce" {
  name        = "${local.dashboard_name}-vpce-sg"
  description = "Allow HTTPS from private subnets to VPC endpoints"
  vpc_id      = aws_vpc.dashboard.id

  ingress {
    description = "HTTPS from private subnets"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [for s in aws_subnet.dashboard_private : s.cidr_block]
  }

  tags = merge(local.dashboard_tags, { Name = "${local.dashboard_name}-vpce-sg" })
}

# S3 Gateway Endpoint (free)
resource "aws_vpc_endpoint" "dashboard_s3" {
  vpc_id            = aws_vpc.dashboard.id
  service_name      = "com.amazonaws.${data.aws_region.current.name}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.dashboard_private.id]

  tags = merge(local.dashboard_tags, { Name = "${local.dashboard_name}-s3-endpoint" })
}

# ECR API Interface Endpoint
resource "aws_vpc_endpoint" "dashboard_ecr_api" {
  vpc_id              = aws_vpc.dashboard.id
  service_name        = "com.amazonaws.${data.aws_region.current.name}.ecr.api"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = aws_subnet.dashboard_private[*].id
  security_group_ids  = [aws_security_group.dashboard_vpce.id]
  private_dns_enabled = true

  tags = merge(local.dashboard_tags, { Name = "${local.dashboard_name}-ecr-api-endpoint" })
}

# ECR DKR Interface Endpoint (for docker pull)
resource "aws_vpc_endpoint" "dashboard_ecr_dkr" {
  vpc_id              = aws_vpc.dashboard.id
  service_name        = "com.amazonaws.${data.aws_region.current.name}.ecr.dkr"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = aws_subnet.dashboard_private[*].id
  security_group_ids  = [aws_security_group.dashboard_vpce.id]
  private_dns_enabled = true

  tags = merge(local.dashboard_tags, { Name = "${local.dashboard_name}-ecr-dkr-endpoint" })
}

# CloudWatch Logs Interface Endpoint
resource "aws_vpc_endpoint" "dashboard_logs" {
  vpc_id              = aws_vpc.dashboard.id
  service_name        = "com.amazonaws.${data.aws_region.current.name}.logs"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = aws_subnet.dashboard_private[*].id
  security_group_ids  = [aws_security_group.dashboard_vpce.id]
  private_dns_enabled = true

  tags = merge(local.dashboard_tags, { Name = "${local.dashboard_name}-logs-endpoint" })
}

# -----------------------------------------------------------------------------
# Security groups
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

  egress {
    description = "To ECS tasks on container port"
    from_port   = var.dashboard_container_port
    to_port     = var.dashboard_container_port
    protocol    = "tcp"
    cidr_blocks = [var.dashboard_vpc_cidr]
  }

  tags = merge(local.dashboard_tags, { Name = "${local.dashboard_name}-alb-sg" })
}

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
  certificate_arn   = var.dashboard_acm_certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.dashboard.arn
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
# CloudWatch Logs
# -----------------------------------------------------------------------------

resource "aws_cloudwatch_log_group" "dashboard" {
  name              = "/aws/ecs/${local.dashboard_name}"
  retention_in_days = var.dashboard_log_retention_days
  kms_key_id        = aws_kms_key.dashboard_logs.arn
  tags              = local.dashboard_tags
}

# -----------------------------------------------------------------------------
# IAM — task execution role (ECR pull, log writes)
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
# IAM — task role (S3 read on artifacts bucket)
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
# ECS cluster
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
# ECS task definition + service (gated on image tag being set)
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
      ],
      var.dashboard_github_token != "" ? [
        { name = "GITHUB_TOKEN", value = var.dashboard_github_token },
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
    aws_vpc_endpoint.dashboard_s3,
    aws_vpc_endpoint.dashboard_ecr_api,
    aws_vpc_endpoint.dashboard_ecr_dkr,
    aws_vpc_endpoint.dashboard_logs,
  ]

  tags = local.dashboard_tags

  lifecycle {
    ignore_changes = [desired_count]
  }
}

# -----------------------------------------------------------------------------
# Outputs
# -----------------------------------------------------------------------------

output "dashboard_alb_dns_name" {
  description = "DNS name of the dashboard ALB."
  value       = aws_lb.dashboard.dns_name
}

output "dashboard_url" {
  description = "URL to access the dashboard (HTTPS)."
  value       = "https://${aws_lb.dashboard.dns_name}"
}

output "dashboard_ecs_cluster" {
  description = "Name of the dashboard ECS cluster."
  value       = aws_ecs_cluster.dashboard.name
}

output "dashboard_image" {
  description = "Image URI currently configured for the dashboard task."
  value       = local.dashboard_service_enabled ? "${var.dashboard_image_repository}:${var.dashboard_image_tag}" : "(not deployed yet)"
}

output "dashboard_log_group" {
  description = "CloudWatch log group for the dashboard task."
  value       = aws_cloudwatch_log_group.dashboard.name
}
