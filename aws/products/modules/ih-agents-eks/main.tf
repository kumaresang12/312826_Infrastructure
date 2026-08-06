# =============================================================================
# EKS Cluster
# =============================================================================

module "eks" {
  source = "../../../foundation/modules/eks"

  cluster_name       = local.cluster_name
  kubernetes_version = var.kubernetes_version

  subnet_ids      = local.resolved_subnet_ids
  node_subnet_ids = local.resolved_subnet_ids

  endpoint_private_access           = true
  endpoint_public_access            = false
  access_config_authentication_mode = "API_AND_CONFIG_MAP"

  vpc_id   = local.resolved_vpc_id
  vpc_cidr = local.resolved_vpc_cidr
  vpn_cidr = var.vpn_cidr

  create_additional_security_group = true

  capacity_type  = var.capacity_type
  instance_types = var.instance_types
  ami_type       = var.ami_type
  desired_size   = var.desired_size
  max_size       = var.max_size
  min_size       = var.min_size
  disk_size      = var.disk_size

  enable_coredns                  = true
  enable_kube_proxy               = true
  enable_vpc_cni                  = true
  enable_ebs_csi_driver           = true
  enable_cloudwatch_observability = var.enable_cloudwatch_observability
  addons_versions                 = var.addons_versions

  tags = var.tags
}

# =============================================================================
# Internal ALB — HTTP only, VPC-internal ingress for ih-agents
# =============================================================================

resource "aws_security_group" "alb" {
  name        = "${local.alb_name}-sg"
  description = "Security group for ih-agents internal ALB"
  vpc_id      = local.resolved_vpc_id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = [local.resolved_vpc_cidr]
    description = "HTTP from VPC"
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [local.resolved_vpc_cidr]
    description = "All traffic within VPC"
  }

  tags = merge(var.tags, {
    Name = "${local.alb_name}-sg"
  })
}

# Allow the ALB to forward to NodePort services on EKS nodes
resource "aws_security_group_rule" "nodes_from_alb" {
  type                     = "ingress"
  from_port                = 30000
  to_port                  = 32767
  protocol                 = "tcp"
  source_security_group_id = aws_security_group.alb.id
  security_group_id        = module.eks.cluster_security_group_id
  description              = "NodePort access from ih-agents internal ALB"
}

resource "aws_lb" "ih_agents" {
  #checkov:skip=CKV2_AWS_20:Internal ALB — callers are within the same VPC; HTTP is intentional, no HTTPS redirect needed
  #checkov:skip=CKV_AWS_150:Deletion protection is caller-controlled via alb_enable_deletion_protection (false for dev/test envs)
  #checkov:skip=CKV_AWS_91:Access logging is caller-controlled via alb_enable_access_logs (opt-in per environment)
  name               = local.alb_name
  internal           = true
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = local.resolved_subnet_ids

  idle_timeout               = 600
  enable_deletion_protection = var.alb_enable_deletion_protection
  drop_invalid_header_fields = true

  dynamic "access_logs" {
    for_each = var.alb_enable_access_logs ? [1] : []
    content {
      bucket  = var.alb_access_logs_bucket
      prefix  = var.alb_access_logs_prefix != "" ? var.alb_access_logs_prefix : "ih-agents-eks/${var.environment_name}"
      enabled = true
    }
  }

  tags = merge(var.tags, {
    Name = local.alb_name
  })
}

# HTTP listener — default 404; the deployment pipeline adds per-agent rules
resource "aws_lb_listener" "http" {
  #checkov:skip=CKV_AWS_2:Internal ALB — HTTP only by design; traffic stays within the VPC
  #checkov:skip=CKV_AWS_103:Internal ALB — HTTP listener, TLS not applicable
  load_balancer_arn = aws_lb.ih_agents.arn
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

  tags = var.tags
}
