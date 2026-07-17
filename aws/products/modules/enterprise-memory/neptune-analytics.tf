# =============================================================================
# Neptune Analytics Graph for Enterprise Memory (Native Terraform)
# =============================================================================
# Creates a Neptune Analytics Graph database for Enterprise Memory with:
# - Empty graph with zero replicas and 32 m-NCU capacity
# - Private Graph Endpoint via Neptune API (see neptune-analytics-private-graph-endpoint-cf.tf)
# - Deletion protection enabled
# - No public connectivity
#
# NOTE: Requires AWS provider >= 6.26.0 for aws_neptunegraph_graph support
# =============================================================================

# -----------------------------------------------------------------------------
# Neptune Analytics Graph (Native Terraform)
# -----------------------------------------------------------------------------

resource "aws_neptunegraph_graph" "enterprise_memory" {
  graph_name          = "${var.environment_name}-riai-enterprise-memory-graph"
  provisioned_memory  = 32
  replica_count       = 0
  deletion_protection = true
  public_connectivity = false

  # No vector search configuration (vector search disabled)
  # Note: vector_search_dimension cannot be 0, so we omit the entire block

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-enterprise-memory-graph"
  })
}

# -----------------------------------------------------------------------------
# Outputs
# -----------------------------------------------------------------------------

output "neptune_analytics_graph_id" {
  description = "Neptune Analytics Graph ID"
  value       = aws_neptunegraph_graph.enterprise_memory.id
}

output "neptune_analytics_graph_arn" {
  description = "Neptune Analytics Graph ARN"
  value       = aws_neptunegraph_graph.enterprise_memory.arn
}

output "neptune_analytics_graph_endpoint" {
  description = "Neptune Analytics Graph endpoint"
  value       = aws_neptunegraph_graph.enterprise_memory.endpoint
}

# =============================================================================
# SSM Parameters — Neptune Analytics Graph Configuration
# =============================================================================
# These parameters are consumed by the Cognee deployment pipeline and
# Kubernetes manifests to locate and connect to the Neptune Analytics graph.
# =============================================================================

resource "aws_ssm_parameter" "neptune_graph_id" {
  name        = "${local.ssm_prefix}/enterprise-memory/neptune/graph-id"
  type        = "String"
  value       = aws_neptunegraph_graph.enterprise_memory.id
  description = "Neptune Analytics Graph ID for Enterprise Memory (used as GRAPH_DATABASE_URL)"

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-enterprise-memory-neptune-graph-id"
  })
}

resource "aws_ssm_parameter" "neptune_graph_database_name" {
  name        = "${local.ssm_prefix}/enterprise-memory/neptune/graph-database-name"
  type        = "String"
  value       = aws_neptunegraph_graph.enterprise_memory.graph_name
  description = "Neptune Analytics Graph database name for Enterprise Memory (GRAPH_DATABASE_NAME)"

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-enterprise-memory-neptune-graph-database-name"
  })
}

resource "aws_ssm_parameter" "neptune_graph_endpoint" {
  name        = "${local.ssm_prefix}/enterprise-memory/neptune/endpoint"
  type        = "String"
  value       = aws_neptunegraph_graph.enterprise_memory.endpoint
  description = "Neptune Analytics Graph endpoint for Enterprise Memory"

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-enterprise-memory-neptune-endpoint"
  })
}

