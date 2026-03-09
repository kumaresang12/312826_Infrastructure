# =============================================================================
# AWS Configuration
# =============================================================================

variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "environment_name" {
  description = "Environment name used for SSM parameter paths (e.g., devops03, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Environment type (sandbox, development, staging, production)"
  type        = string
  default     = "sandbox"
}

# Note: eks_cluster_name is now read from SSM via ssm-inputs.tf
# The variable below is kept for backward compatibility but deprecated
variable "eks_cluster_name" {
  description = "DEPRECATED: EKS Cluster name - now read from SSM. Keep empty to use SSM."
  type        = string
  default     = ""
}

# =============================================================================
# Keycloak Configuration
# =============================================================================

variable "keycloak_namespace" {
  description = "Kubernetes namespace for Keycloak"
  type        = string
  default     = "keycloak"
}

variable "keycloak_service_port" {
  description = "Keycloak service port"
  type        = number
  default     = 8080
}

variable "keycloak_replicas" {
  description = "Number of Keycloak replicas"
  type        = number
  default     = 1
}

# =============================================================================
# Keycloak Resource Configuration
# =============================================================================

variable "keycloak_cpu_request" {
  description = "CPU request for Keycloak pods"
  type        = string
  default     = "500m"
}

variable "keycloak_cpu_limit" {
  description = "CPU limit for Keycloak pods"
  type        = string
  default     = "2"
}

variable "keycloak_memory_request" {
  description = "Memory request for Keycloak pods"
  type        = string
  default     = "1Gi"
}

variable "keycloak_memory_limit" {
  description = "Memory limit for Keycloak pods"
  type        = string
  default     = "2Gi"
}

variable "keycloak_log_level" {
  description = "Keycloak log level (DEBUG, INFO, WARN, ERROR)"
  type        = string
  default     = "INFO"
}

# =============================================================================
# Aurora/PostgreSQL Configuration
# =============================================================================

variable "use_aurora_ssm" {
  description = "Whether to read Aurora endpoint from SSM Parameter Store"
  type        = bool
  default     = true
}

variable "aurora_endpoint" {
  description = "Aurora PostgreSQL endpoint for Keycloak database (only used if use_aurora_ssm is false)"
  type        = string
  default     = ""
}

variable "postgresql_user" {
  description = "PostgreSQL admin user"
  type        = string
  default     = "admincoe"
}

variable "postgresql_password" {
  description = "PostgreSQL admin password"
  type        = string
  sensitive   = true
}

# =============================================================================
# Keycloak Admin Configuration
# =============================================================================

variable "keycloak_admin_user" {
  description = "Keycloak admin username"
  type        = string
  default     = "admin"
}

variable "keycloak_admin_password" {
  description = "Keycloak admin password"
  type        = string
  sensitive   = true
}

# =============================================================================
# Keycloak Client/Realm Configuration
# =============================================================================

variable "client_alias" {
  description = "Client alias for Keycloak realm"
  type        = string
}

variable "client_display_name" {
  description = "Client Display Name for Keycloak realm"
  type        = string
  default     = ""
}

# =============================================================================
# OIDC Identity Provider Configuration
# =============================================================================

variable "enable_oidc_identity_provider" {
  description = "Enable external OpenID Connect (OIDC) identity provider configuration in Keycloak"
  type        = bool
  default     = false
}

variable "oidc_identity_provider_alias" {
  description = "Alias for the OIDC identity provider in Keycloak"
  type        = string
  default     = "external-oidc"
}

variable "oidc_identity_provider_display_name" {
  description = "Display name for the OIDC identity provider"
  type        = string
  default     = "External OIDC"
}

variable "oidc_identity_provider_authorization_url" {
  description = "OIDC authorization endpoint URL"
  type        = string
  default     = ""
}

variable "oidc_identity_provider_token_url" {
  description = "OIDC token endpoint URL"
  type        = string
  default     = ""
}

variable "oidc_identity_provider_user_info_url" {
  description = "OIDC userinfo endpoint URL"
  type        = string
  default     = ""
}

variable "oidc_identity_provider_jwks_url" {
  description = "OIDC JWKS endpoint URL"
  type        = string
  default     = ""
}

variable "oidc_identity_provider_issuer" {
  description = "OIDC issuer URL used for token issuer validation"
  type        = string
  default     = ""
}

variable "oidc_identity_provider_logout_url" {
  description = "OIDC end-session logout endpoint URL"
  type        = string
  default     = ""
}

variable "oidc_identity_provider_client_id" {
  description = "OIDC client ID registered in the external identity provider"
  type        = string
  default     = ""
}

variable "oidc_identity_provider_client_secret" {
  description = "OIDC client secret registered in the external identity provider"
  type        = string
  default     = ""
  sensitive   = true
}

variable "oidc_identity_provider_sync_mode" {
  description = "Default sync mode for users brokered from this OIDC provider (IMPORT, FORCE, LEGACY)"
  type        = string
  default     = "IMPORT"
}

variable "oidc_identity_provider_default_scopes" {
  description = "Space-separated OIDC scopes requested from the external identity provider"
  type        = string
  default     = "openid profile email"
}

variable "oidc_identity_provider_hide_on_login_page" {
  description = "Hide the OIDC identity provider button from the Keycloak login page"
  type        = bool
  default     = false
}

variable "oidc_identity_provider_enabled" {
  description = "Whether users can log in through this OIDC identity provider"
  type        = bool
  default     = true
}

variable "oidc_identity_provider_client_auth_method" {
  description = "OIDC client authentication method (client_secret_post, client_secret_basic, client_secret_jwt, private_key_jwt)"
  type        = string
  default     = "client_secret_post"
}

variable "oidc_identity_provider_enable_role_mappers" {
  description = "Enable claim-to-realm-role mappers for OIDC identity provider"
  type        = bool
  default     = true
}

variable "oidc_identity_provider_enable_group_mappers" {
  description = "Enable claim-to-group mappers for OIDC identity provider"
  type        = bool
  default     = true
}

variable "oidc_identity_provider_roles_claim_name" {
  description = "OIDC claim name containing external role values used for realm role mapping"
  type        = string
  default     = "roles"
}

variable "oidc_identity_provider_groups_claim_name" {
  description = "OIDC claim name containing external group values used for group mapping"
  type        = string
  default     = "groups"
}

variable "oidc_identity_provider_mapper_sync_mode" {
  description = "Sync mode for OIDC identity provider mappers (INHERIT, IMPORT, FORCE, LEGACY)"
  type        = string
  default     = "INHERIT"
}

# =============================================================================
# SMTP Configuration
# =============================================================================

variable "smtp_host" {
  description = "SMTP server host for email notifications"
  type        = string
  default     = ""
}

variable "smtp_port" {
  description = "SMTP server port"
  type        = string
  default     = "587"
}

variable "smtp_from" {
  description = "SMTP from email address"
  type        = string
  default     = "noreply@example.com"
}

variable "smtp_user" {
  description = "SMTP user for authentication"
  type        = string
  default     = ""
}

variable "smtp_password" {
  description = "SMTP password for authentication"
  type        = string
  default     = ""
  sensitive   = true
}

# =============================================================================
# ALB Integration (read from SSM but can be overridden)
# =============================================================================

variable "enable_alb_integration" {
  description = "Enable ALB integration (listener rule, target group). Set to false if ALB is not yet deployed."
  type        = bool
  default     = true
}

variable "alb_https_listener_arn" {
  description = "DEPRECATED: ARN of the ALB HTTPS listener - now read from SSM"
  type        = string
  default     = ""
}

variable "autoscaling_group_name" {
  description = "DEPRECATED: Name of the EKS node group autoscaling group - now read from SSM"
  type        = string
  default     = ""
}

variable "vpc_id" {
  description = "DEPRECATED: VPC ID - now read from SSM"
  type        = string
  default     = ""
}

variable "keycloak_health_check_path" {
  description = "Health check path for Keycloak target group"
  type        = string
  default     = "/keycloak/realms/master"
}

variable "keycloak_health_check_interval" {
  description = "Health check interval in seconds"
  type        = number
  default     = 30
}

variable "keycloak_health_check_timeout" {
  description = "Health check timeout in seconds"
  type        = number
  default     = 5
}

variable "alb_listener_rule_priority" {
  description = "Priority for the Keycloak ALB listener rule"
  type        = number
  default     = 100
}

# =============================================================================
# Tagging Configuration
# =============================================================================

variable "client_id" {
  description = "Client identifier (e.g., devops03, pesb01)"
  type        = string
}

variable "product" {
  description = "Product name for resource tagging (e.g., common, tools, connectors)"
  type        = string
  default     = "common"
}

variable "owner" {
  description = "Owner team for resource tagging (e.g., SRE, PE)"
  type        = string
  default     = "SRE"
}

variable "managed_by" {
  description = "Team managing this infrastructure (optional, defaults to 'SRE IAC DevOps')"
  type        = string
  default     = "SRE IAC DevOps"
}

variable "tags" {
  description = "Additional tags to apply to resources (merged with common_tags)"
  type        = map(string)
  default     = {}
}

# =============================================================================
# Dynamic URL Configuration
# =============================================================================
# These variables enable dynamic URL construction for Keycloak.
# URLs are derived using the pattern: https://{environment_name}.{domain_name}/keycloak
# Example: https://devops03.app-coe.com/keycloak
# =============================================================================

variable "domain_name" {
  description = "Base domain name for URL construction. If not provided, reads from SSM."
  type        = string
  default     = ""
}

variable "use_ssm_domain" {
  description = "Whether to read domain_name from SSM Parameter Store"
  type        = bool
  default     = true
}

variable "enable_https" {
  description = "Whether to use HTTPS for derived URLs"
  type        = bool
  default     = true
}