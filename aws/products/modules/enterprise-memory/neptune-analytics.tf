# =============================================================================
# Neptune Analytics Graph for Enterprise Memory
# =============================================================================
# Creates a Neptune Analytics Graph database for Enterprise Memory with:
# - Empty graph with zero replicas and 32 m-NCU capacity
# - Private endpoint (no public connectivity)
# - Deletion protection enabled
# - Security group allowing access from EKS cluster
# =============================================================================

# -----------------------------------------------------------------------------
# Security Group for Neptune Analytics
# -----------------------------------------------------------------------------

resource "aws_security_group" "neptune_analytics" {
  count = var.enable_neptune_analytics ? 1 : 0

  name        = "${var.environment_name}-riai-neptune-analytics-sg"
  description = "Security group for Neptune Analytics Graph (Enterprise Memory)"
  vpc_id      = var.vpc_id

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-analytics-sg"
  })
}

# Inbound rule: Allow HTTPS (443) from EKS cluster security group
resource "aws_vpc_security_group_ingress_rule" "neptune_analytics_https_from_eks" {
  count = var.enable_neptune_analytics ? 1 : 0

  security_group_id            = aws_security_group.neptune_analytics[0].id
  description                  = "Allow HTTPS from EKS cluster"
  from_port                    = 443
  to_port                      = 443
  ip_protocol                  = "tcp"
  referenced_security_group_id = var.eks_cluster_security_group_id

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-from-eks"
  })
}

# Outbound rule: Allow HTTPS (443) to internet
resource "aws_vpc_security_group_egress_rule" "neptune_analytics_https_outbound" {
  count = var.enable_neptune_analytics ? 1 : 0

  security_group_id = aws_security_group.neptune_analytics[0].id
  description       = "Allow HTTPS to internet"
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
  cidr_ipv4         = "0.0.0.0/0"

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-https-out"
  })
}

# Outbound rule: Allow HTTP (80) to internet
resource "aws_vpc_security_group_egress_rule" "neptune_analytics_http_outbound" {
  count = var.enable_neptune_analytics ? 1 : 0

  security_group_id = aws_security_group.neptune_analytics[0].id
  description       = "Allow HTTP to internet"
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
  cidr_ipv4         = "0.0.0.0/0"

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-http-out"
  })
}

# -----------------------------------------------------------------------------
# Neptune Analytics Graph
# -----------------------------------------------------------------------------

resource "aws_neptuneanalytics_graph" "enterprise_memory" {
  count = var.enable_neptune_analytics ? 1 : 0

  graph_name = "${var.environment_name}-riai-enterprise-memory-graph"

  # Empty graph with zero replicas and 32 m-NCU
  replica_count            = 0
  provisioned_memory       = 32
  deletion_protection      = true
  public_connectivity      = false

  # Vector search is not enabled
  vector_search_configuration {
    vector_search_dimension = 0
  }

  # Subnet IDs for private connectivity (requires 2 subnets)
  subnet_ids = slice(var.private_subnet_ids, 0, min(2, length(var.private_subnet_ids)))

  # Security group for network access control
  security_group_ids = [aws_security_group.neptune_analytics[0].id]

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-enterprise-memory-graph"
  })
}

# -----------------------------------------------------------------------------
# Outputs
# -----------------------------------------------------------------------------

output "neptune_analytics_graph_id" {
  description = "Neptune Analytics Graph ID"
  value       = var.enable_neptune_analytics ? aws_neptuneanalytics_graph.enterprise_memory[0].id : null
}

output "neptune_analytics_graph_arn" {
  description = "Neptune Analytics Graph ARN"
  value       = var.enable_neptune_analytics ? aws_neptuneanalytics_graph.enterprise_memory[0].arn : null
}

output "neptune_analytics_graph_endpoint" {
  description = "Neptune Analytics Graph endpoint"
  value       = var.enable_neptune_analytics ? aws_neptuneanalytics_graph.enterprise_memory[0].endpoint : null
}

output "neptune_analytics_security_group_id" {
  description = "Security group ID for Neptune Analytics Graph"
  value       = var.enable_neptune_analytics ? aws_security_group.neptune_analytics[0].id : null
}
