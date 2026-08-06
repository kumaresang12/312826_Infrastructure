# =============================================================================
# Variables for Marketplace Submodule
# =============================================================================

variable "environment_name" {
  description = "Name of the environment (e.g., devops01, devops18, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Type of environment (sandbox, development, production)"
  type        = string
}

variable "aws_region" {
  description = "AWS region for deployment"
  type        = string
}

# -----------------------------------------------------------------------------
# Keycloak Configuration (passed from parent module)
# -----------------------------------------------------------------------------

variable "keycloak_realm_name" {
  description = "Keycloak realm name"
  type        = string
}

variable "keycloak_external_url" {
  description = "Keycloak external URL"
  type        = string
}

variable "keycloak_name_prefix" {
  description = "Prefix used for Marketplace Keycloak role/group naming"
  type        = string
  default     = "312826-RIAI"
}

variable "keycloak_name_env_code" {
  description = "Environment code segment used in Marketplace Keycloak role/group names"
  type        = string
  default     = "N"
}

variable "oidc_identity_provider_alias" {
  description = "Alias of external OIDC identity provider configured in Keycloak"
  type        = string
  default     = "accenture-oidc"
}

variable "oidc_identity_provider_mapper_sync_mode" {
  description = "Sync mode applied by Marketplace identity provider mappers"
  type        = string
  default     = "FORCE"
}

variable "enable_oidc_role_mappers" {
  description = "Whether to create Marketplace identity provider mappers"
  type        = bool
  default     = true
}

variable "keycloak_default_group_mode" {
  description = "Controls creation of new generic groups. 'restricted' creates them; 'permissive' skips them."
  type        = string
  default     = "restricted"
}

variable "enable_granular_env_access" {
  description = "Whether to create the authorized_idp data source lookup and new generic groups."
  type        = bool
  default     = false
}

variable "keycloak_client_id" {
  description = "Keycloak client ID for Marketplace"
  type        = string
  default     = "marketplace-web-core"
}

variable "keycloak_client_id_backend" {
  description = "Keycloak client ID for Marketplace Backend"
  type        = string
  default     = "marketplace-backend-core"
}

# -----------------------------------------------------------------------------
# URL Configuration
# -----------------------------------------------------------------------------

variable "domain_name" {
  description = "Base domain name"
  type        = string
  default     = ""
}

variable "marketplace_cdn_custom_domain" {
  description = "Pre-constructed CDN custom domain (e.g., 'banking-bg-marketplace-cdn.reinventionai.accenture.com'). Built by the parent products module using subdomain_name."
  type        = string
  default     = ""
}

variable "marketplace_path" {
  description = "URL path for Marketplace"
  type        = string
  default     = "/riai/marketplace"
}

variable "environment_base_url" {
  description = "Base URL for the environment (e.g., https://devops18.riai.rockwellautomation.com)"
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# ALB Configuration (for .well-known listener rule)
# -----------------------------------------------------------------------------

variable "alb_https_listener_arn" {
  description = "ARN of the ALB HTTPS listener (from foundation)"
  type        = string
  default     = ""
}

variable "nginx_ingress_target_group_arn" {
  description = "ARN of the NGINX Ingress target group (from foundation)"
  type        = string
  default     = ""
}

variable "name_prefix" {
  description = "Prefix for resource naming (e.g., devops01-riai)"
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# Tagging
# -----------------------------------------------------------------------------

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}

# -----------------------------------------------------------------------------
# IRSA Configuration
# -----------------------------------------------------------------------------

variable "marketplace_namespace" {
  description = "Kubernetes namespace where marketplace pods run"
  type        = string
  default     = "marketplace"
}

variable "marketplace_service_account_name" {
  description = "Kubernetes service account name for marketplace IRSA"
  type        = string
  default     = "secretstoremcp-sa"
}

# -----------------------------------------------------------------------------
# CDN Custom Domain
# -----------------------------------------------------------------------------

variable "marketplace_cdn_acm_certificate_arn" {
  description = "ACM certificate ARN (must be in us-east-1) for the marketplace CDN custom domain. When set, CloudFront uses this cert with SNI and enforces TLSv1.2_2021. When empty, CloudFront uses its default certificate."
  type        = string
  default     = ""
}
