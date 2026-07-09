# =============================================================================
# Neptune Analytics Private Graph Endpoint (AWSCC native resource)
# =============================================================================
# Creates a graph-specific private endpoint using the AWSCC provider.
# awscc_neptunegraph_private_graph_endpoint is available since AWSCC ~> 1.x
# The aws provider (hashicorp/aws) does not yet have this resource natively.
#
# This endpoint will appear in the AWS Console under:
# Neptune Analytics > Graphs > [Graph Name] > Connectivity & security > Graph private endpoints
# =============================================================================

# Data source to get current AWS region
data "aws_region" "current" {}

# Data source to get VPC details (CIDR block for SG rules)
data "aws_vpc" "neptune_endpoint_vpc" {
  id = var.vpc_id
}

# Security group for Neptune Analytics Private Graph Endpoint
resource "aws_security_group" "neptune_vpc_endpoint" {
  name        = "${var.environment_name}-riai-neptune-vpce-sg"
  description = "Security group for Neptune Analytics Private Graph Endpoint"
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

# Inbound rule: Allow Neptune Analytics port (8182) from VPC CIDR (Neptune internal communication)
resource "aws_vpc_security_group_ingress_rule" "neptune_vpce_graph_from_vpc" {
  security_group_id = aws_security_group.neptune_vpc_endpoint.id
  description       = "Allow Neptune internal communication on port 8182 from VPC"
  from_port         = 8182
  to_port           = 8182
  ip_protocol       = "tcp"
  cidr_ipv4         = data.aws_vpc.neptune_endpoint_vpc.cidr_block

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-graph-from-vpc"
  })
}

# Outbound rule: Allow HTTPS (443) - required for AWS service communication
resource "aws_vpc_security_group_egress_rule" "neptune_vpce_https_outbound" {
  security_group_id = aws_security_group.neptune_vpc_endpoint.id
  description       = "Allow HTTPS outbound for AWS service communication"
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
  cidr_ipv4         = "0.0.0.0/0"

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-vpce-https-out"
  })
}

# Outbound rule: Allow Neptune Analytics port (8182) to VPC CIDR
resource "aws_vpc_security_group_egress_rule" "neptune_vpce_graph_outbound" {
  security_group_id = aws_security_group.neptune_vpc_endpoint.id
  description       = "Allow Neptune Analytics Graph port outbound to VPC"
  from_port         = 8182
  to_port           = 8182
  ip_protocol       = "tcp"
  cidr_ipv4         = data.aws_vpc.neptune_endpoint_vpc.cidr_block

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-vpce-graph-out"
  })
}

# Outbound rule: Allow HTTP (80) - required for metadata/health checks
resource "aws_vpc_security_group_egress_rule" "neptune_vpce_http_outbound" {
  security_group_id = aws_security_group.neptune_vpc_endpoint.id
  description       = "Allow HTTP outbound"
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
  cidr_ipv4         = "0.0.0.0/0"

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-vpce-http-out"
  })
}

resource "awscc_neptunegraph_private_graph_endpoint" "enterprise_memory" {
  graph_identifier   = aws_neptunegraph_graph.enterprise_memory.id
  vpc_id             = var.vpc_id
  subnet_ids         = slice(var.private_subnet_ids, 0, min(2, length(var.private_subnet_ids)))
  security_group_ids = [aws_security_group.neptune_vpc_endpoint.id]

  depends_on = [
    aws_neptunegraph_graph.enterprise_memory,
    aws_vpc_security_group_egress_rule.neptune_vpce_https_outbound,
    aws_vpc_security_group_egress_rule.neptune_vpce_graph_outbound,
    aws_vpc_security_group_egress_rule.neptune_vpce_http_outbound,
    aws_vpc_security_group_ingress_rule.neptune_vpce_https_from_eks,
    aws_vpc_security_group_ingress_rule.neptune_vpce_graph_from_eks,
    aws_vpc_security_group_ingress_rule.neptune_vpce_graph_from_vpc,
  ]
}

# -----------------------------------------------------------------------------
# Outputs
# -----------------------------------------------------------------------------

output "neptune_private_graph_endpoint_vpc_id" {
  description = "VPC ID for which the Private Graph Endpoint was created"
  value       = awscc_neptunegraph_private_graph_endpoint.enterprise_memory.vpc_id
}

output "neptune_private_graph_endpoint_vpc_endpoint_id" {
  description = "VPC Endpoint ID for the Neptune Analytics Private Graph Endpoint"
  value       = awscc_neptunegraph_private_graph_endpoint.enterprise_memory.vpc_endpoint_id
}

# -----------------------------------------------------------------------------
# Import existing endpoint (created manually via AWS Console)
# Import ID format: {graph_id}_{vpc_id}
# Remove this block after the first successful "tofu apply" that imports it.
# -----------------------------------------------------------------------------
import {
  to = awscc_neptunegraph_private_graph_endpoint.enterprise_memory
  id = "g-nqt9tfk8g7_vpc-077a877aa9a941e5f"
}
