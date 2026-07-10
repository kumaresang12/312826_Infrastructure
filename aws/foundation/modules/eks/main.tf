# Additional Security Group for EKS Cluster
resource "aws_security_group" "additional" {
  count = var.create_additional_security_group ? 1 : 0

  name        = var.additional_security_group_name != null ? var.additional_security_group_name : "${var.cluster_name}-additional-sg"
  description = var.additional_security_group_description
  vpc_id      = var.vpc_id

  tags = merge(var.tags, {
    Name = var.additional_security_group_name != null ? var.additional_security_group_name : "${var.cluster_name}-additional-sg"
  })
}

# Security Group Rules for Additional Security Group
resource "aws_security_group_rule" "additional" {
  count = var.create_additional_security_group ? length(var.additional_security_group_rules) : 0

  type              = var.additional_security_group_rules[count.index].type
  from_port         = var.additional_security_group_rules[count.index].from_port
  to_port           = var.additional_security_group_rules[count.index].to_port
  protocol          = var.additional_security_group_rules[count.index].protocol
  cidr_blocks       = var.additional_security_group_rules[count.index].cidr_blocks
  description       = var.additional_security_group_rules[count.index].description
  security_group_id = aws_security_group.additional[0].id
}

# Egress rules for Additional Security Group
resource "aws_security_group_rule" "additional_egress_https" {
  count = var.create_additional_security_group ? 1 : 0

  type              = "egress"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "HTTPS outbound"
  security_group_id = aws_security_group.additional[0].id
}

resource "aws_security_group_rule" "additional_egress_http" {
  count = var.create_additional_security_group ? 1 : 0

  type              = "egress"
  from_port         = 80
  to_port           = 80
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "HTTP outbound"
  security_group_id = aws_security_group.additional[0].id
}

resource "aws_security_group_rule" "additional_egress_dns_tcp" {
  count = var.create_additional_security_group ? 1 : 0

  type              = "egress"
  from_port         = 53
  to_port           = 53
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "DNS TCP outbound"
  security_group_id = aws_security_group.additional[0].id
}

resource "aws_security_group_rule" "additional_egress_dns_udp" {
  count = var.create_additional_security_group ? 1 : 0

  type              = "egress"
  from_port         = 53
  to_port           = 53
  protocol          = "udp"
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "DNS UDP outbound"
  security_group_id = aws_security_group.additional[0].id
}

resource "aws_security_group_rule" "additional_egress_vpc_all" {
  count = var.create_additional_security_group ? 1 : 0

  type              = "egress"
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  cidr_blocks       = [var.vpc_cidr]
  description       = "All traffic within VPC"
  security_group_id = aws_security_group.additional[0].id
}

# EKS Cluster
resource "aws_eks_cluster" "main" {
  name     = var.cluster_name
  role_arn = aws_iam_role.eks_cluster.arn
  version  = var.kubernetes_version

  vpc_config {
    subnet_ids              = var.subnet_ids
    endpoint_private_access = var.endpoint_private_access
    endpoint_public_access  = var.endpoint_public_access
    public_access_cidrs     = var.public_access_cidrs
    security_group_ids      = var.create_additional_security_group ? [aws_security_group.additional[0].id] : []
  }

  access_config {
    authentication_mode = var.access_config_authentication_mode
  }

  enabled_cluster_log_types = var.enabled_cluster_log_types

  depends_on = [
    aws_iam_role_policy_attachment.eks_cluster_policy,
    aws_iam_role_policy_attachment.eks_vpc_resource_controller,
  ]

  tags = merge(var.tags, {
    isto_containers = "aws_eks"
  })

  lifecycle {
    ignore_changes = [
      vpc_config[0].public_access_cidrs
    ]
  }
}

# Cluster Security Group Rules - Manage the EKS-created security group
# Egress Rules for Cluster Security Group
resource "aws_security_group_rule" "cluster_egress_https" {
  type              = "egress"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "HTTPS outbound for AWS API calls"
  security_group_id = aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
}

resource "aws_security_group_rule" "cluster_egress_http" {
  type              = "egress"
  from_port         = 80
  to_port           = 80
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "HTTP outbound"
  security_group_id = aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
}

resource "aws_security_group_rule" "cluster_egress_dns_tcp" {
  type              = "egress"
  from_port         = 53
  to_port           = 53
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "DNS TCP outbound"
  security_group_id = aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
}

resource "aws_security_group_rule" "cluster_egress_dns_udp" {
  type              = "egress"
  from_port         = 53
  to_port           = 53
  protocol          = "udp"
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "DNS UDP outbound"
  security_group_id = aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
}

# Egress rules for control plane to node communication
resource "aws_security_group_rule" "cluster_egress_kubelet" {
  type              = "egress"
  from_port         = 10250
  to_port           = 10250
  protocol          = "tcp"
  cidr_blocks       = [var.vpc_cidr]
  description       = "Kubelet API - control plane to nodes"
  security_group_id = aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
}

# Egress rules for control plane to node communication
resource "aws_security_group_rule" "cluster_egress_postgres" {
  type              = "egress"
  from_port         = 5432
  to_port           = 5432
  protocol          = "tcp"
  cidr_blocks       = [var.vpc_cidr]
  description       = "PostgreSQL Outbound"
  security_group_id = aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
}

resource "aws_security_group_rule" "cluster_egress_webhook" {
  type              = "egress"
  from_port         = 9443
  to_port           = 9443
  protocol          = "tcp"
  cidr_blocks       = [var.vpc_cidr]
  description       = "Webhook - control plane to pods"
  security_group_id = aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
}

# Ingress Rules for Cluster Security Group - Required for internal communication
resource "aws_security_group_rule" "cluster_ingress_webhook" {
  type              = "ingress"
  from_port         = 9443
  to_port           = 9443
  protocol          = "tcp"
  cidr_blocks       = [var.vpc_cidr]
  description       = "AWS Load Balancer Controller webhook"
  security_group_id = aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
}

resource "aws_security_group_rule" "cluster_ingress_kubelet" {
  type              = "ingress"
  from_port         = 10250
  to_port           = 10250
  protocol          = "tcp"
  cidr_blocks       = [var.vpc_cidr]
  description       = "Kubelet API"
  security_group_id = aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
}

resource "aws_security_group_rule" "cluster_ingress_https" {
  type              = "ingress"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = [var.vpc_cidr]
  description       = "HTTPS from VPC"
  security_group_id = aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
}

# Ingress Rules for Cluster Security Group - Required for VPN communication
resource "aws_security_group_rule" "cluster_ingress_webhook_vpn" {
  type              = "ingress"
  from_port         = 9443
  to_port           = 9443
  protocol          = "tcp"
  cidr_blocks       = [var.vpn_cidr]
  description       = "AWS Load Balancer Controller webhook"
  security_group_id = aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
}

resource "aws_security_group_rule" "cluster_ingress_kubelet_vpn" {
  type              = "ingress"
  from_port         = 10250
  to_port           = 10250
  protocol          = "tcp"
  cidr_blocks       = [var.vpn_cidr]
  description       = "Kubelet API"
  security_group_id = aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
}

resource "aws_security_group_rule" "cluster_ingress_https_vpn" {
  type              = "ingress"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = [var.vpn_cidr]
  description       = "HTTPS from VPN"
  security_group_id = aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
}

# OIDC Provider for EKS cluster
resource "aws_iam_openid_connect_provider" "eks" {
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = ["9e99a48a9960b14926bb7f3b02e22da2b0ab7280"] # EKS OIDC root CA thumbprint
  url             = aws_eks_cluster.main.identity[0].oidc[0].issuer

  tags = var.tags
}

# EKS Node Group
resource "aws_eks_node_group" "main" {
  cluster_name    = aws_eks_cluster.main.name
  node_group_name = var.node_group_name != null ? var.node_group_name : "${var.cluster_name}-nodes"
  node_role_arn   = aws_iam_role.eks_nodes.arn
  subnet_ids      = var.node_subnet_ids

  capacity_type  = var.capacity_type
  instance_types = var.instance_types
  ami_type       = var.ami_type
  disk_size      = var.disk_size

  labels = var.kubernetes_labels

  scaling_config {
    desired_size = var.desired_size
    max_size     = var.max_size
    min_size     = var.min_size
  }

  update_config {
    max_unavailable = var.max_unavailable
  }

  # Ensure that IAM Role permissions are created before and deleted after EKS Node Group handling.
  depends_on = [
    aws_iam_role_policy_attachment.eks_worker_node_policy,
    aws_iam_role_policy_attachment.eks_cni_policy,
    aws_iam_role_policy_attachment.eks_container_registry_policy,
  ]

  tags = merge(var.tags, {
    isto_containers = "aws_eks"
  })
}

# EKS Cluster IAM Role
resource "aws_iam_role" "eks_cluster" {
  name = "${var.cluster_name}-cluster-role"

  assume_role_policy = jsonencode({
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "eks.amazonaws.com"
      }
    }]
    Version = "2012-10-17"
  })

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "eks_cluster_policy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
  role       = aws_iam_role.eks_cluster.name
}

resource "aws_iam_role_policy_attachment" "eks_vpc_resource_controller" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSVPCResourceController"
  role       = aws_iam_role.eks_cluster.name
}

# EKS Node Group IAM Role
resource "aws_iam_role" "eks_nodes" {
  name = "${var.cluster_name}-node-role"

  assume_role_policy = jsonencode({
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "ec2.amazonaws.com"
      }
    }]
    Version = "2012-10-17"
  })

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "eks_worker_node_policy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
  role       = aws_iam_role.eks_nodes.name
}

resource "aws_iam_role_policy_attachment" "eks_cni_policy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
  role       = aws_iam_role.eks_nodes.name
}

resource "aws_iam_role_policy_attachment" "eks_container_registry_policy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
  role       = aws_iam_role.eks_nodes.name
}

# EKS Add-ons
resource "aws_eks_addon" "coredns" {
  count = var.enable_coredns ? 1 : 0

  cluster_name                    = aws_eks_cluster.main.name
  addon_name                      = "coredns"
  addon_version                   = lookup(var.addons_versions, "coredns", null)
  resolve_conflicts_on_create     = "OVERWRITE"
  resolve_conflicts_on_update     = "OVERWRITE"
  service_account_role_arn        = null

  depends_on = [aws_eks_node_group.main]

  tags = var.tags
}

resource "aws_eks_addon" "kube_proxy" {
  count = var.enable_kube_proxy ? 1 : 0

  cluster_name                    = aws_eks_cluster.main.name
  addon_name                      = "kube-proxy"
  addon_version                   = lookup(var.addons_versions, "kube-proxy", null)
  resolve_conflicts_on_create     = "OVERWRITE"
  resolve_conflicts_on_update     = "OVERWRITE"
  service_account_role_arn        = null

  tags = var.tags
}

resource "aws_eks_addon" "vpc_cni" {
  count = var.enable_vpc_cni ? 1 : 0

  cluster_name                    = aws_eks_cluster.main.name
  addon_name                      = "vpc-cni"
  addon_version                   = lookup(var.addons_versions, "vpc-cni", null)
  resolve_conflicts_on_create     = "OVERWRITE"
  resolve_conflicts_on_update     = "OVERWRITE"
  service_account_role_arn        = null

  tags = var.tags
}

resource "aws_eks_addon" "ebs_csi_driver" {
  count = var.enable_ebs_csi_driver ? 1 : 0

  cluster_name                    = aws_eks_cluster.main.name
  addon_name                      = "aws-ebs-csi-driver"
  addon_version                   = lookup(var.addons_versions, "aws-ebs-csi-driver", null)
  resolve_conflicts_on_create     = "OVERWRITE"
  resolve_conflicts_on_update     = "OVERWRITE"
  service_account_role_arn        = aws_iam_role.ebs_csi_driver[0].arn

  depends_on = [
    aws_iam_role_policy_attachment.ebs_csi_driver,
    aws_eks_node_group.main
  ]

  tags = var.tags
}

resource "aws_eks_addon" "efs_csi_driver" {
  count = var.enable_efs_csi_driver ? 1 : 0

  cluster_name                    = aws_eks_cluster.main.name
  addon_name                      = "aws-efs-csi-driver"
  addon_version                   = lookup(var.addons_versions, "aws-efs-csi-driver", null)
  resolve_conflicts_on_create     = "OVERWRITE"
  resolve_conflicts_on_update     = "OVERWRITE"
  service_account_role_arn        = aws_iam_role.efs_csi_driver[0].arn

  timeouts {
    create = "30m"
    update = "30m"
    delete = "30m"
  }

  depends_on = [
    aws_iam_role_policy_attachment.efs_csi_driver,
    aws_eks_node_group.main
  ]

  tags = var.tags
}

resource "aws_eks_addon" "cloudwatch_observability" {
  count = var.enable_cloudwatch_observability ? 1 : 0

  cluster_name                    = aws_eks_cluster.main.name
  addon_name                      = "amazon-cloudwatch-observability"
  addon_version                   = lookup(var.addons_versions, "amazon-cloudwatch-observability", null)
  resolve_conflicts_on_create     = "OVERWRITE"
  resolve_conflicts_on_update     = "OVERWRITE"
  service_account_role_arn        = aws_iam_role.cloudwatch_observability[0].arn

  depends_on = [
    aws_iam_role_policy_attachment.cloudwatch_observability,
    aws_eks_node_group.main
  ]

  tags = var.tags
}

# =============================================================================
# AWS Secrets Store CSI Driver Provider (ASCP)
# =============================================================================
# Enables mounting secrets from AWS Secrets Manager and SSM Parameter Store
# directly into pods as files via the Secrets Store CSI Driver.
#
# Benefits:
# - Secrets are never stored in Terraform state or Helm release history
# - Fine-grained access control via IRSA on individual pods
#
# The addon bundles both:
# - secrets-store-csi-driver (Kubernetes SIG project)
# - secrets-store-csi-driver-provider-aws (AWS-specific provider)
#
# Usage:
# 1. Create SecretProviderClass resources referencing Secrets Manager secrets
# 2. Mount the CSI volume in pods
# 3. Optionally sync to Kubernetes Secrets for env var consumption
#
# Secret Rotation:
# The EKS addon does NOT enable automatic secret rotation by default (it's an
# alpha feature requiring --enable-secret-rotation flag). For env var updates
# when secrets change, use Stakater Reloader (enable_reloader=true in helm_addons):
# - Add annotation: secret.reloader.stakater.com/reload: "my-secret"
# - Reloader watches the synced K8s Secret and triggers pod rolling restart
#
# For file-based secrets (read from /mnt/secrets/app/), rotation would work
# automatically if enabled, and the app just needs to watch for file changes.
#
# Docs: https://docs.aws.amazon.com/secretsmanager/latest/userguide/integrating_ascp_irsa.html
#
# NOTE: The EKS addon doesn't support syncSecret configuration (that's a Helm value).
# Consumers needing secretObjects sync must create their own ClusterRole/ClusterRoleBinding
# to grant the CSI driver SA permission to manage secrets. See litellm module for example.
# =============================================================================
resource "aws_eks_addon" "secrets_store_csi_driver" {
  cluster_name                = aws_eks_cluster.main.name
  addon_name                  = "aws-secrets-store-csi-driver-provider"
  addon_version               = lookup(var.addons_versions, "aws-secrets-store-csi-driver-provider", null)
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  # No IRSA role needed for the addon itself - it uses node IAM role for basic ops.
  # Individual pods use their own IRSA roles for fine-grained Secrets Manager access.

  depends_on = [aws_eks_node_group.main]

  tags = var.tags
}

# IAM Role for CloudWatch Observability
resource "aws_iam_role" "cloudwatch_observability" {
  count = var.enable_cloudwatch_observability ? 1 : 0

  name = "${var.cluster_name}-cloudwatch-observability-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRoleWithWebIdentity"
        Effect = "Allow"
        Condition = {
          StringEquals = {
            "${replace(aws_eks_cluster.main.identity[0].oidc[0].issuer, "https://", "")}:sub" = "system:serviceaccount:amazon-cloudwatch:cloudwatch-agent"
            "${replace(aws_eks_cluster.main.identity[0].oidc[0].issuer, "https://", "")}:aud" = "sts.amazonaws.com"
          }
        }
        Principal = {
          Federated = aws_iam_openid_connect_provider.eks.arn
        }
      }
    ]
  })

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "cloudwatch_observability" {
  count = var.enable_cloudwatch_observability ? 1 : 0

  policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
  role       = aws_iam_role.cloudwatch_observability[0].name
}

# IAM Role for EBS CSI Driver
resource "aws_iam_role" "ebs_csi_driver" {
  count = var.enable_ebs_csi_driver ? 1 : 0

  name = "${var.cluster_name}-ebs-csi-driver-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRoleWithWebIdentity"
        Effect = "Allow"
        Condition = {
          StringEquals = {
            "${replace(aws_eks_cluster.main.identity[0].oidc[0].issuer, "https://", "")}:sub" = "system:serviceaccount:kube-system:ebs-csi-controller-sa"
            "${replace(aws_eks_cluster.main.identity[0].oidc[0].issuer, "https://", "")}:aud" = "sts.amazonaws.com"
          }
        }
        Principal = {
          Federated = aws_iam_openid_connect_provider.eks.arn
        }
      }
    ]
  })

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "ebs_csi_driver" {
  count = var.enable_ebs_csi_driver ? 1 : 0

  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
  role       = aws_iam_role.ebs_csi_driver[0].name
}

# IAM Role for EFS CSI Driver
resource "aws_iam_role" "efs_csi_driver" {
  count = var.enable_efs_csi_driver ? 1 : 0

  name = "${var.cluster_name}-efs-csi-driver-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRoleWithWebIdentity"
        Effect = "Allow"
        Condition = {
          StringEquals = {
            "${replace(aws_eks_cluster.main.identity[0].oidc[0].issuer, "https://", "")}:sub" = "system:serviceaccount:kube-system:efs-csi-controller-sa"
            "${replace(aws_eks_cluster.main.identity[0].oidc[0].issuer, "https://", "")}:aud" = "sts.amazonaws.com"
          }
        }
        Principal = {
          Federated = aws_iam_openid_connect_provider.eks.arn
        }
      }
    ]
  })

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "efs_csi_driver" {
  count = var.enable_efs_csi_driver ? 1 : 0

  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonEFSCSIDriverPolicy"
  role       = aws_iam_role.efs_csi_driver[0].name
}

# Data source to get AWS account ID
data "aws_caller_identity" "current" {}

# EKS Access Entry for Admin User (for API mode)
resource "aws_eks_access_entry" "admin" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:user/DevOpsOTDeployment"
  type          = "STANDARD"

  depends_on = [aws_eks_cluster.main]
}

resource "aws_eks_access_policy_association" "admin" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:user/DevOpsOTDeployment"
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }

  depends_on = [aws_eks_access_entry.admin]
}

