# Local values for dynamic naming based on client and environment
locals {
  # Environment code mapping for database naming (used in some legacy contexts)
  environment_code = var.environment_type == "production" ? "p" : var.environment_type == "staging" ? "s" : "d"
  
  # =============================================================================
  # Naming Convention: ${environment_name}-${client_id}[-${functional_id}][-${resource_type}]
  # - functional_id: only needed if multiple resources of same type (keep short)
  # - resource_type: 2-3 char code matching AWS standards (eks, sql, efs, alb, tg, etc.)
  # =============================================================================
  
  # Subdomain for external URLs (defaults to environment_name if not specified)
  # This allows decoupling external URLs from internal identifiers for Blue-Green deployments
  subdomain_name = var.subdomain_name != "" ? var.subdomain_name : var.environment_name
  
  # Base naming prefix
  name_prefix = "${var.environment_name}-${lower(var.client_id)}"
  
  # EKS cluster
  eks_cluster_name = "${var.environment_name}-${lower(var.client_id)}-eks"
  
  # EFS
  efs_name = "${var.environment_name}-${lower(var.client_id)}-efs"

  # ALB naming convention: {environment_name}-{client_id}-alb
  alb_name = "${var.environment_name}-${lower(var.client_id)}-alb"
  
  # S3 bucket for ALB access logs
  alb_logs_bucket_name = "${var.environment_name}-${lower(var.client_id)}-alb-logs-s3"

  # =============================================================================
  # Dynamic URL Construction
  # Pattern: https://{environment_name}.{domain_name}
  # Example: https://devops18.riai.accenture.com
  # 
  # NOTE: Module-specific URLs (keycloak, temporal, milvus, opa) are managed
  # by their respective modules, not foundation. Foundation only provides
  # the base URL for the environment.
  # =============================================================================
  
  # URL protocol based on enable_https setting
  url_protocol = var.enable_https ? "https" : "http"
  
  # Base URL for the environment (e.g., https://devops03.riai.accenture.com)
  # Uses subdomain_name (defaults to environment_name) to support Blue-Green deployments
  # Returns empty string if domain_name is not configured
  environment_base_url = var.domain_name != "" ? "${local.url_protocol}://${local.subdomain_name}.${var.domain_name}" : ""

  # =============================================================================
  # Common tags for all resources
  # Note: CreatedDate is NOT included here because timestamp() changes on every apply
  # and causes resources to be replaced unnecessarily. Set CreatedDate manually if needed.
  # =============================================================================
  common_tags = {
    EnvironmentName = var.environment_name
    ClientId        = var.client_id
    Product         = var.product
    Owner           = var.owner
    ManagedBy       = var.managed_by
  }
}