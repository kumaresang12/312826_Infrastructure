# =============================================================================
# Neptune Analytics VPC Endpoint (Native Terraform)
# =============================================================================
# Creates an Interface VPC Endpoint for Neptune Analytics service.
# This allows private connectivity to Neptune Analytics from within the VPC.
#
# Benefits over CloudFormation Private Graph Endpoint:
# - Native Terraform resource (no CloudFormation workaround)
# - Service-level endpoint (not graph-specific, no timing issues)
# - Works with any Neptune Analytics Graph in the region
# - Automatic private DNS resolution
#
# Requirements:
# - Requires private subnets in the VPC (at least 2 for HA)
# - Security group controls access from EKS cluster
# =============================================================================

# Security group for Neptune Analytics VPC Endpoint
resource "aws_security_group" "neptune_vpc_endpoint" {
  name        = "${var.environment_name}-riai-neptune-vpce-sg"
  description = "Security group for Neptune Analytics VPC Endpoint"
  vpc_id      = var.vpc_id

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-vpce-sg"
  })
}

# Inbound rule: Allow HTTPS (443) from EKS cluster security group
resource "aws_vpc_security_group_ingress_rule" "neptune_vpce_https_from_eks" {
  security_group_id            = aws_security_group.neptune_vpc_endpoint.id
  description                  = "Allow HTTPS from EKS cluster to Neptune VPC Endpoint"
  from_port                    = 443
  to_port                      = 443
  ip_protocol                  = "tcp"
  referenced_security_group_id = var.eks_cluster_security_group_id

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-vpce-from-eks"
  })
}

# Inbound rule: Allow Neptune Analytics port (8182) from EKS cluster
resource "aws_vpc_security_group_ingress_rule" "neptune_vpce_graph_from_eks" {
  security_group_id            = aws_security_group.neptune_vpc_endpoint.id
  description                  = "Allow Neptune Analytics Graph access from EKS cluster"
  from_port                    = 8182
  to_port                      = 8182
  ip_protocol                  = "tcp"
  referenced_security_group_id = var.eks_cluster_security_group_id

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-graph-from-eks"
  })
}

# VPC Endpoint for Neptune Analytics service
resource "aws_vpc_endpoint" "neptune_analytics" {
  vpc_id              = var.vpc_id
  service_name        = "com.amazonaws.${data.aws_region.current.name}.neptune-graph"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = var.private_subnet_ids
  security_group_ids  = [aws_security_group.neptune_vpc_endpoint.id]
  private_dns_enabled = true

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-analytics-vpce"
  })
}

# Data source to get current AWS region
data "aws_region" "current" {}

# -----------------------------------------------------------------------------
# Outputs
# -----------------------------------------------------------------------------

output "neptune_analytics_vpc_endpoint_id" {
  description = "VPC Endpoint ID for Neptune Analytics"
  value       = aws_vpc_endpoint.neptune_analytics.id
}

output "neptune_analytics_vpc_endpoint_dns_entries" {
  description = "DNS entries for Neptune Analytics VPC Endpoint"
  value       = aws_vpc_endpoint.neptune_analytics.dns_entry
}

output "neptune_analytics_vpc_endpoint_state" {
  description = "State of Neptune Analytics VPC Endpoint"
  value       = aws_vpc_endpoint.neptune_analytics.state
}
