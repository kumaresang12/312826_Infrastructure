# =============================================================================
# Integration Hub Agents — EKS Cluster (replacement for the ECS Fargate substrate)
# =============================================================================
#
# A dedicated EKS cluster for Integration Hub agent workloads, plus an internal
# HTTP ALB that fronts NodePort services on the nodes. The cluster is provisioned
# through the shared foundation EKS module.
#
# Everything here is gated by var.enable_ih_agents_eks so Integration Hub can be
# deployed to an environment without bringing up the EKS agents substrate. This
# lives alongside the ECS substrate (ih-agents.tf) during the ECS→EKS migration.
#
# Network inputs (VPC, CIDR, subnets) are read from SSM published by the Network
# module. Key cluster/ALB identifiers are published back to SSM under
# /${var.environment_name}/riai/ih-agents-eks/... for the deployment pipeline.
# =============================================================================

locals {
  ih_agents_eks_cluster_name  = "${var.environment_name}-${lower(var.client_id)}-ih-agents-eks"
  ih_agents_eks_alb_name_full = "${var.environment_name}-${lower(var.client_id)}-ih-agents-alb"
  # ALB names are limited to 32 characters
  ih_agents_eks_alb_name = substr(local.ih_agents_eks_alb_name_full, 0, min(32, length(local.ih_agents_eks_alb_name_full)))

  ih_agents_eks_tags = merge(var.tags, {
    Application = "integration_hub"
    Subsystem   = "ih-agents-eks"
  })
}

# -----------------------------------------------------------------------------
# SSM inputs — VPC, CIDR and subnets published by the Network module
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "ih_agents_eks_vpc_id" {
  count = var.enable_ih_agents_eks ? 1 : 0
  name  = "${local.ssm_prefix}/network/vpc_id"
}

data "aws_ssm_parameter" "ih_agents_eks_vpc_cidr" {
  count = var.enable_ih_agents_eks ? 1 : 0
  name  = "${local.ssm_prefix}/network/vpc_cidr"
}

data "aws_ssm_parameter" "ih_agents_eks_subnet_ids" {
  count = var.enable_ih_agents_eks ? 1 : 0
  name  = "${local.ssm_prefix}/network/eks_subnet_ids"
}

locals {
  ih_agents_eks_vpc_id     = try(data.aws_ssm_parameter.ih_agents_eks_vpc_id[0].value, "")
  ih_agents_eks_vpc_cidr   = try(data.aws_ssm_parameter.ih_agents_eks_vpc_cidr[0].value, "")
  ih_agents_eks_subnet_ids = try(split(",", data.aws_ssm_parameter.ih_agents_eks_subnet_ids[0].value), [])
}

# =============================================================================
# EKS Cluster (via shared foundation module)
# =============================================================================

module "ih_agents_eks" {
  source = "../../../foundation/modules/eks"
  count  = var.enable_ih_agents_eks ? 1 : 0

  cluster_name       = local.ih_agents_eks_cluster_name
  kubernetes_version = var.ih_agents_eks_kubernetes_version

  subnet_ids      = local.ih_agents_eks_subnet_ids
  node_subnet_ids = local.ih_agents_eks_subnet_ids

  endpoint_private_access           = true
  endpoint_public_access            = false
  access_config_authentication_mode = "API_AND_CONFIG_MAP"

  vpc_id   = local.ih_agents_eks_vpc_id
  vpc_cidr = local.ih_agents_eks_vpc_cidr
  vpn_cidr = var.ih_agents_eks_vpn_cidr

  create_additional_security_group = true

  capacity_type  = var.ih_agents_eks_capacity_type
  instance_types = var.ih_agents_eks_instance_types
  ami_type       = var.ih_agents_eks_ami_type
  desired_size   = var.ih_agents_eks_desired_size
  max_size       = var.ih_agents_eks_max_size
  min_size       = var.ih_agents_eks_min_size
  disk_size      = var.ih_agents_eks_disk_size

  enable_coredns                  = true
  enable_kube_proxy               = true
  enable_vpc_cni                  = true
  enable_ebs_csi_driver           = true
  enable_cloudwatch_observability = var.ih_agents_eks_enable_cloudwatch_observability
  addons_versions                 = var.ih_agents_eks_addons_versions

  tags = local.ih_agents_eks_tags
}

# =============================================================================
# Internal ALB — HTTP only, VPC-internal ingress for ih-agents
# =============================================================================

resource "aws_security_group" "ih_agents_eks_alb" {
  count       = var.enable_ih_agents_eks ? 1 : 0
  name        = "${local.ih_agents_eks_alb_name}-sg"
  description = "Security group for ih-agents internal ALB (EKS)"
  vpc_id      = local.ih_agents_eks_vpc_id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = [local.ih_agents_eks_vpc_cidr]
    description = "HTTP from VPC"
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [local.ih_agents_eks_vpc_cidr]
    description = "All traffic within VPC"
  }

  tags = merge(local.ih_agents_eks_tags, {
    Name = "${local.ih_agents_eks_alb_name}-sg"
  })
}

# Allow the ALB to forward to NodePort services on the EKS nodes
resource "aws_security_group_rule" "ih_agents_eks_nodes_from_alb" {
  count                    = var.enable_ih_agents_eks ? 1 : 0
  type                     = "ingress"
  from_port                = 30000
  to_port                  = 32767
  protocol                 = "tcp"
  source_security_group_id = aws_security_group.ih_agents_eks_alb[0].id
  security_group_id        = module.ih_agents_eks[0].cluster_security_group_id
  description              = "NodePort access from ih-agents internal ALB"
}

resource "aws_lb" "ih_agents_eks" {
  #checkov:skip=CKV2_AWS_20:Internal ALB — callers are within the same VPC; HTTP is intentional, no HTTPS redirect needed
  #checkov:skip=CKV_AWS_150:Deletion protection is caller-controlled via ih_agents_eks_alb_enable_deletion_protection (false for dev/test envs)
  #checkov:skip=CKV_AWS_91:Access logging is caller-controlled via ih_agents_eks_alb_enable_access_logs (opt-in per environment)
  count = var.enable_ih_agents_eks ? 1 : 0

  name               = local.ih_agents_eks_alb_name
  internal           = true
  load_balancer_type = "application"
  security_groups    = [aws_security_group.ih_agents_eks_alb[0].id]
  subnets            = local.ih_agents_eks_subnet_ids

  idle_timeout               = 600
  enable_deletion_protection = var.ih_agents_eks_alb_enable_deletion_protection
  drop_invalid_header_fields = true

  dynamic "access_logs" {
    for_each = var.ih_agents_eks_alb_enable_access_logs ? [1] : []
    content {
      bucket  = var.ih_agents_eks_alb_access_logs_bucket
      prefix  = var.ih_agents_eks_alb_access_logs_prefix != "" ? var.ih_agents_eks_alb_access_logs_prefix : "ih-agents-eks/${var.environment_name}"
      enabled = true
    }
  }

  tags = merge(local.ih_agents_eks_tags, {
    Name = local.ih_agents_eks_alb_name
  })
}

# HTTP listener — default 404; the deployment pipeline adds per-agent rules
resource "aws_lb_listener" "ih_agents_eks_http" {
  #checkov:skip=CKV_AWS_2:Internal ALB — HTTP only by design; traffic stays within the VPC
  #checkov:skip=CKV_AWS_103:Internal ALB — HTTP listener, TLS not applicable
  count = var.enable_ih_agents_eks ? 1 : 0

  load_balancer_arn = aws_lb.ih_agents_eks[0].arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "fixed-response"

    fixed_response {
      content_type = "text/plain"
      message_body = "Unknown ih-agent host"
      status_code  = "404"
    }
  }

  tags = local.ih_agents_eks_tags
}

# =============================================================================
# SSM outputs — cluster/ALB identifiers consumed by the deployment pipeline
# =============================================================================

resource "aws_ssm_parameter" "ih_agents_eks_cluster_name" {
  count       = var.enable_ih_agents_eks ? 1 : 0
  name        = "${local.ssm_prefix}/ih-agents-eks/cluster_name"
  type        = "String"
  value       = module.ih_agents_eks[0].cluster_name
  description = "IH-Agents EKS cluster name"
  overwrite   = true
  tags        = local.ih_agents_eks_tags
}

resource "aws_ssm_parameter" "ih_agents_eks_cluster_endpoint" {
  count       = var.enable_ih_agents_eks ? 1 : 0
  name        = "${local.ssm_prefix}/ih-agents-eks/cluster_endpoint"
  type        = "String"
  value       = module.ih_agents_eks[0].cluster_endpoint
  description = "IH-Agents EKS cluster API endpoint"
  overwrite   = true
  tags        = local.ih_agents_eks_tags
}

resource "aws_ssm_parameter" "ih_agents_eks_oidc_provider_arn" {
  count       = var.enable_ih_agents_eks ? 1 : 0
  name        = "${local.ssm_prefix}/ih-agents-eks/oidc_provider_arn"
  type        = "String"
  value       = module.ih_agents_eks[0].oidc_provider_arn
  description = "IH-Agents EKS OIDC provider ARN for IRSA"
  overwrite   = true
  tags        = local.ih_agents_eks_tags
}

resource "aws_ssm_parameter" "ih_agents_eks_alb_listener_arn" {
  count       = var.enable_ih_agents_eks ? 1 : 0
  name        = "${local.ssm_prefix}/ih-agents-eks/alb_listener_arn"
  type        = "String"
  value       = aws_lb_listener.ih_agents_eks_http[0].arn
  description = "IH-Agents internal ALB HTTP listener ARN (pipeline adds per-agent rules here)"
  overwrite   = true
  tags        = local.ih_agents_eks_tags
}

resource "aws_ssm_parameter" "ih_agents_eks_alb_dns_name" {
  count       = var.enable_ih_agents_eks ? 1 : 0
  name        = "${local.ssm_prefix}/ih-agents-eks/alb_dns_name"
  type        = "String"
  value       = aws_lb.ih_agents_eks[0].dns_name
  description = "IH-Agents internal ALB DNS name"
  overwrite   = true
  tags        = local.ih_agents_eks_tags
}
