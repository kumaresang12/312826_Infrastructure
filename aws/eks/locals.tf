# Local values for dynamic naming based on client and environment
locals {
  # Environment code mapping for database naming (used in some legacy contexts)
  environment_code = var.environment_type == "production" ? "p" : var.environment_type == "staging" ? "s" : "d"
  
  # =============================================================================
  # Naming Convention: ${environment_name}-${client_id}[-${functional_id}][-${resource_type}]
  # - functional_id: only needed if multiple resources of same type (keep short)
  # - resource_type: 2-3 char code matching AWS standards (eks, sql, efs, alb, tg, etc.)
  # =============================================================================
  
  # Base naming prefix
  name_prefix = "${var.environment_name}-${lower(var.client_id)}"
  
  # EKS cluster
  eks_cluster_name = "${var.environment_name}-${lower(var.client_id)}-eks"
  
  # Aurora PostgreSQL
  aurora_cluster_name         = "${var.environment_name}-${lower(var.client_id)}-sql"
  aurora_instance_name        = "${local.aurora_cluster_name}-01"
  aurora_db_subnet_group_name = "${var.environment_name}-${lower(var.client_id)}-sql-sng"
  aurora_final_snapshot_id    = "${var.environment_name}-${lower(var.client_id)}-sql-final-${formatdate("YYYYMMDDhhmm", timestamp())}"
  
  # EFS
  efs_name = "${var.environment_name}-${lower(var.client_id)}-efs"
  
  # =============================================================================
  # Common tags for all resources
  # Note: CreatedDate is NOT included here because timestamp() changes on every apply
  # and causes resources to be replaced unnecessarily. Set CreatedDate manually if needed.
  # =============================================================================
  common_tags = {
    EnvironmentName = var.environment_name
    EnvironmentType = var.environment_type
    ClientId        = var.client_id
    Product         = var.product
    Owner           = var.owner
    ManagedBy       = var.managed_by
  }
}