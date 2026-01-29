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
  
  # EFS
  efs_name = "${var.environment_name}-${lower(var.client_id)}-efs"

  # ALB naming convention: {environment_name}-{client_id}-alb
  alb_name = "${var.environment_name}-${lower(var.client_id)}-alb"

  # =============================================================================
  # GitHub Actions OIDC IAM Role Naming
  # Pattern: github-actions-${environment_name}-deploy
  # This enables ARN derivation: arn:aws:iam::${ACCOUNT_ID}:role/${role_name}
  # =============================================================================
  github_actions_role_name = "github-actions-${var.environment_name}-deploy"
  
  # GitHub OIDC allowed environments (defaults to current environment if not specified)
  github_oidc_environments = length(var.github_oidc_allowed_environments) > 0 ? var.github_oidc_allowed_environments : [var.environment_name]

  # =============================================================================
  # Dynamic URL Construction
  # Pattern: https://{environment_name}.{domain_name}/{service}
  # Example: https://devops03.app-coe.com/keycloak
  # 
  # These URLs are stored in SSM for consumption by downstream modules:
  #   - /environment/base_url -> https://devops03.app-coe.com
  #   - /keycloak/external_url -> https://devops03.app-coe.com/keycloak
  #   - /temporal/external_url -> https://devops03.app-coe.com/temporal
  #   - /milvus/external_url -> https://devops03.app-coe.com/milvus
  # =============================================================================
  
  # URL protocol based on enable_https setting
  url_protocol = var.enable_https ? "https" : "http"
  
  # Base URL for the environment (e.g., https://devops03.app-coe.com)
  # Returns empty string if domain_name is not configured
  environment_base_url = var.domain_name != "" ? "${local.url_protocol}://${var.environment_name}.${var.domain_name}" : ""
  
  # Service-specific external URLs
  # These are used for external access (ALB routing, SSO callbacks, etc.)
  keycloak_external_url = var.domain_name != "" ? "${local.environment_base_url}/keycloak" : ""
  temporal_external_url = var.domain_name != "" ? "${local.environment_base_url}/temporal" : ""
  milvus_external_url   = var.domain_name != "" ? "${local.environment_base_url}/milvus" : ""
  opa_external_url      = var.domain_name != "" ? "${local.environment_base_url}/opa" : ""
  
  # Keycloak realm URL for OIDC configuration (used by Temporal and other services)
  keycloak_realm_url = var.domain_name != "" ? "${local.keycloak_external_url}/realms/riai-sec" : ""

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