# =============================================================================
# Integration Hub Agents — EKS Auto Mode Cluster (replaces the ECS substrate)
# =============================================================================
#
# A dedicated EKS cluster for Integration Hub agent workloads, running in
# EKS Auto Mode, plus an internal HTTP ALB fronting the agent services.
#
# This cluster is self-contained (it does NOT use the shared foundation EKS
# module, which is a classic managed-node-group cluster). It is inspired by the
# core-cluster Auto Mode ADR (RIAI-8981): AWS manages compute + block storage +
# load balancing together, nodes are Bottlerocket, and the CoreDNS / kube-proxy /
# VPC CNI / EBS CSI add-ons are owned by Auto Mode (so we do not install them).
# CloudWatch Observability is retained as an opt-in add-on.
#
# Everything is gated by var.enable_ih_agents_eks so Integration Hub can be
# deployed without bringing up the EKS agents substrate. This lives alongside
# the ECS substrate (ih-agents.tf) during the ECS→EKS migration.
#
# Network inputs (VPC, CIDR, subnets) are read from SSM published by the Network
# module. Key cluster/ALB identifiers are published back to SSM under
# /${var.environment_name}/riai/ih-agents-eks/... for the deployment pipeline.
# =============================================================================

locals {
  ih_agents_eks_cluster_name  = "${var.environment_name}-${lower(var.client_id)}-ih-agents-eks"
  ih_agents_eks_alb_name_full = "${var.environment_name}-${lower(var.client_id)}-ih-agents-alb"
  # ALB names are limited to 32 characters
  ih_agents_eks_alb_name = substr(local.ih_agents_eks_alb_name_full, 0, 32)

  # OIDC issuer (without scheme) for IRSA trust conditions
  ih_agents_eks_oidc_issuer = var.enable_ih_agents_eks ? replace(aws_eks_cluster.ih_agents_eks[0].identity[0].oidc[0].issuer, "https://", "") : ""

  ih_agents_eks_tags = merge(var.tags, {
    Application = "integration_hub"
    Subsystem   = "ih-agents-eks"
  })
}

data "aws_caller_identity" "ih_agents_eks" {
  count = var.enable_ih_agents_eks ? 1 : 0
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
# IAM — EKS Auto Mode cluster role
# =============================================================================
# The cluster role needs the base cluster policy plus the four Auto Mode
# service policies (compute, block storage, load balancing, networking) so the
# EKS-managed controllers can provision nodes, EBS volumes, and load balancers.

resource "aws_iam_role" "ih_agents_eks_cluster" {
  count = var.enable_ih_agents_eks ? 1 : 0

  name = "${local.ih_agents_eks_cluster_name}-cluster-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "eks.amazonaws.com" }
      Action = [
        "sts:AssumeRole",
        "sts:TagSession",
      ]
    }]
  })

  tags = local.ih_agents_eks_tags
}

locals {
  ih_agents_eks_cluster_policies = [
    "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy",
    "arn:aws:iam::aws:policy/AmazonEKSComputePolicy",
    "arn:aws:iam::aws:policy/AmazonEKSBlockStoragePolicy",
    "arn:aws:iam::aws:policy/AmazonEKSLoadBalancingPolicy",
    "arn:aws:iam::aws:policy/AmazonEKSNetworkingPolicy",
  ]
}

resource "aws_iam_role_policy_attachment" "ih_agents_eks_cluster" {
  for_each = var.enable_ih_agents_eks ? toset(local.ih_agents_eks_cluster_policies) : []

  role       = aws_iam_role.ih_agents_eks_cluster[0].name
  policy_arn = each.value
}

# =============================================================================
# IAM — EKS Auto Mode node role
# =============================================================================
# Auto Mode nodes use the minimal worker-node permissions plus ECR pull.

resource "aws_iam_role" "ih_agents_eks_node" {
  count = var.enable_ih_agents_eks ? 1 : 0

  name = "${local.ih_agents_eks_cluster_name}-node-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = local.ih_agents_eks_tags
}

locals {
  ih_agents_eks_node_policies = [
    "arn:aws:iam::aws:policy/AmazonEKSWorkerNodeMinimalPolicy",
    "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryPullOnly",
  ]
}

resource "aws_iam_role_policy_attachment" "ih_agents_eks_node" {
  for_each = var.enable_ih_agents_eks ? toset(local.ih_agents_eks_node_policies) : []

  role       = aws_iam_role.ih_agents_eks_node[0].name
  policy_arn = each.value
}

# =============================================================================
# EKS Auto Mode cluster
# =============================================================================

resource "aws_eks_cluster" "ih_agents_eks" {
  count = var.enable_ih_agents_eks ? 1 : 0

  name     = local.ih_agents_eks_cluster_name
  role_arn = aws_iam_role.ih_agents_eks_cluster[0].arn
  version  = var.ih_agents_eks_kubernetes_version

  # Auto Mode requires API (or API_AND_CONFIG_MAP) authentication and does not
  # bootstrap the self-managed add-ons — it manages CoreDNS/kube-proxy/CNI/EBS.
  bootstrap_self_managed_addons = false

  access_config {
    authentication_mode = "API"
  }

  vpc_config {
    subnet_ids              = local.ih_agents_eks_subnet_ids
    endpoint_private_access = true
    endpoint_public_access  = false
  }

  # Auto Mode: compute + block storage + load balancing are enabled together.
  compute_config {
    enabled       = true
    node_pools    = var.ih_agents_eks_node_pools
    node_role_arn = aws_iam_role.ih_agents_eks_node[0].arn
  }

  kubernetes_network_config {
    elastic_load_balancing {
      enabled = true
    }
  }

  storage_config {
    block_storage {
      enabled = true
    }
  }

  enabled_cluster_log_types = ["api", "audit", "authenticator", "controllerManager", "scheduler"]

  depends_on = [
    aws_iam_role_policy_attachment.ih_agents_eks_cluster,
    aws_iam_role_policy_attachment.ih_agents_eks_node,
  ]

  tags = merge(local.ih_agents_eks_tags, {
    isto_containers = "aws_eks"
  })
}

# Allow the Kubernetes API (private endpoint) to be reached from within the VPC
# and over the Hub VPN, so the deployment pipeline can operate the cluster.
resource "aws_security_group_rule" "ih_agents_eks_api_from_vpc" {
  count             = var.enable_ih_agents_eks ? 1 : 0
  type              = "ingress"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = [local.ih_agents_eks_vpc_cidr]
  description       = "HTTPS to the EKS API from the VPC"
  security_group_id = aws_eks_cluster.ih_agents_eks[0].vpc_config[0].cluster_security_group_id
}

resource "aws_security_group_rule" "ih_agents_eks_api_from_vpn" {
  count             = var.enable_ih_agents_eks ? 1 : 0
  type              = "ingress"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = [var.ih_agents_eks_vpn_cidr]
  description       = "HTTPS to the EKS API from the Hub VPN"
  security_group_id = aws_eks_cluster.ih_agents_eks[0].vpc_config[0].cluster_security_group_id
}

# =============================================================================
# OIDC provider — for IRSA (e.g. the forward-engineering agents role)
# =============================================================================
resource "aws_iam_openid_connect_provider" "ih_agents_eks" {
  count = var.enable_ih_agents_eks ? 1 : 0

  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = ["9e99a48a9960b14926bb7f3b02e22da2b0ab7280"] # EKS OIDC root CA thumbprint
  url             = aws_eks_cluster.ih_agents_eks[0].identity[0].oidc[0].issuer

  tags = local.ih_agents_eks_tags
}

# =============================================================================
# Cluster access entry for the deployment principal (API auth mode)
# =============================================================================
resource "aws_eks_access_entry" "ih_agents_eks_admin" {
  count = var.enable_ih_agents_eks ? 1 : 0

  cluster_name  = aws_eks_cluster.ih_agents_eks[0].name
  principal_arn = "arn:aws:iam::${data.aws_caller_identity.ih_agents_eks[0].account_id}:user/DevOpsOTDeployment"
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "ih_agents_eks_admin" {
  count = var.enable_ih_agents_eks ? 1 : 0

  cluster_name  = aws_eks_cluster.ih_agents_eks[0].name
  principal_arn = "arn:aws:iam::${data.aws_caller_identity.ih_agents_eks[0].account_id}:user/DevOpsOTDeployment"
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }

  depends_on = [aws_eks_access_entry.ih_agents_eks_admin]
}

# =============================================================================
# CloudWatch Observability add-on (retained under Auto Mode — opt-in)
# =============================================================================
resource "aws_iam_role" "ih_agents_eks_cloudwatch" {
  count = var.enable_ih_agents_eks && var.ih_agents_eks_enable_cloudwatch_observability ? 1 : 0

  name = "${local.ih_agents_eks_cluster_name}-cloudwatch-observability-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRoleWithWebIdentity"
      Principal = { Federated = aws_iam_openid_connect_provider.ih_agents_eks[0].arn }
      Condition = {
        StringEquals = {
          "${local.ih_agents_eks_oidc_issuer}:sub" = "system:serviceaccount:amazon-cloudwatch:cloudwatch-agent"
          "${local.ih_agents_eks_oidc_issuer}:aud" = "sts.amazonaws.com"
        }
      }
    }]
  })

  tags = local.ih_agents_eks_tags
}

resource "aws_iam_role_policy_attachment" "ih_agents_eks_cloudwatch" {
  count = var.enable_ih_agents_eks && var.ih_agents_eks_enable_cloudwatch_observability ? 1 : 0

  role       = aws_iam_role.ih_agents_eks_cloudwatch[0].name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
}

resource "aws_eks_addon" "ih_agents_eks_cloudwatch" {
  count = var.enable_ih_agents_eks && var.ih_agents_eks_enable_cloudwatch_observability ? 1 : 0

  cluster_name                = aws_eks_cluster.ih_agents_eks[0].name
  addon_name                  = "amazon-cloudwatch-observability"
  addon_version               = lookup(var.ih_agents_eks_addons_versions, "amazon-cloudwatch-observability", null)
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"
  service_account_role_arn    = aws_iam_role.ih_agents_eks_cloudwatch[0].arn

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

  tags = merge(local.ih_agents_eks_tags, {
    Name = "${local.ih_agents_eks_alb_name}-sg"
  })
}

resource "aws_security_group_rule" "ih_agents_eks_alb_ingress_http" {
  count             = var.enable_ih_agents_eks ? 1 : 0
  type              = "ingress"
  from_port         = 80
  to_port           = 80
  protocol          = "tcp"
  cidr_blocks       = [local.ih_agents_eks_vpc_cidr]
  security_group_id = aws_security_group.ih_agents_eks_alb[0].id
  description       = "HTTP from VPC"
}

resource "aws_security_group_rule" "ih_agents_eks_alb_egress_to_cluster" {
  count                    = var.enable_ih_agents_eks ? 1 : 0
  type                     = "egress"
  from_port                = 0
  to_port                  = 65535
  protocol                 = "tcp"
  source_security_group_id = aws_eks_cluster.ih_agents_eks[0].vpc_config[0].cluster_security_group_id
  security_group_id        = aws_security_group.ih_agents_eks_alb[0].id
  description              = "TCP to cluster nodes/pods"
}

# Allow the ALB to reach the agent pods/nodes. Under Auto Mode the recommended
# pattern is ip-target registration via a TargetGroupBinding (pod ENIs carry the
# cluster security group); this rule permits that traffic. Per-agent target
# groups and listener rules are attached by the deployment pipeline.
resource "aws_security_group_rule" "ih_agents_eks_nodes_from_alb" {
  count                    = var.enable_ih_agents_eks ? 1 : 0
  type                     = "ingress"
  from_port                = 0
  to_port                  = 65535
  protocol                 = "tcp"
  source_security_group_id = aws_security_group.ih_agents_eks_alb[0].id
  security_group_id        = aws_eks_cluster.ih_agents_eks[0].vpc_config[0].cluster_security_group_id
  description              = "Agent traffic from ih-agents internal ALB"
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
  value       = aws_eks_cluster.ih_agents_eks[0].name
  description = "IH-Agents EKS cluster name"
  overwrite   = true
  tags        = local.ih_agents_eks_tags
}

resource "aws_ssm_parameter" "ih_agents_eks_cluster_endpoint" {
  count       = var.enable_ih_agents_eks ? 1 : 0
  name        = "${local.ssm_prefix}/ih-agents-eks/cluster_endpoint"
  type        = "String"
  value       = aws_eks_cluster.ih_agents_eks[0].endpoint
  description = "IH-Agents EKS cluster API endpoint"
  overwrite   = true
  tags        = local.ih_agents_eks_tags
}

resource "aws_ssm_parameter" "ih_agents_eks_oidc_provider_arn" {
  count       = var.enable_ih_agents_eks ? 1 : 0
  name        = "${local.ssm_prefix}/ih-agents-eks/oidc_provider_arn"
  type        = "String"
  value       = aws_iam_openid_connect_provider.ih_agents_eks[0].arn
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
