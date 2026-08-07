# =============================================================================
# Keycloak Module - Variables (Azure)
# =============================================================================
# Azure-flavored mirror of aws/keycloak/variables.tf. AWS-specific variables
# (aws_region, eks_cluster_name, alb_*, autoscaling_group_name, vpc_id, ALB
# health-check tunables) are replaced by their Azure equivalents (subscription,
# Key Vault handover, AKS access toggle, AGIC ingress).
# =============================================================================

# =============================================================================
# Azure / Environment Configuration
# =============================================================================

variable "subscription_id" {
  description = "Azure subscription ID. Leave empty to use the credentials' default subscription."
  type        = string
  default     = ""
}

variable "location" {
  description = "Azure region (accepted for workflow parity; Keycloak runs on the existing AKS cluster and creates no regional resources)."
  type        = string
  default     = ""
}

variable "environment_name" {
  description = "Environment name used for handover secret names (e.g., devops03, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Environment type (sandbox, development, staging, production)"
  type        = string
  default     = "sandbox"
}

# =============================================================================
# Handover Key Vault (azure/parameter-store)
# =============================================================================

variable "key_vault_name" {
  description = "Name of the shared handover Key Vault (e.g., riai-sandbox-kv)"
  type        = string
}

variable "key_vault_resource_group_name" {
  description = "Resource group containing the shared handover Key Vault"
  type        = string
}

variable "publish_handover_outputs" {
  description = "Publish Keycloak handover secrets (namespace, endpoint, URLs, realm) to the Key Vault"
  type        = bool
  default     = true
}

# =============================================================================
# AKS Access
# =============================================================================

variable "read_aks_from_key_vault" {
  description = "Read AKS cluster-name / resource-group from the handover Key Vault (published by azure/foundation)"
  type        = bool
  default     = true
}

variable "aks_cluster_name_override" {
  description = "AKS cluster name (used only when read_aks_from_key_vault = false)"
  type        = string
  default     = ""
}

variable "aks_resource_group_override" {
  description = "AKS resource group (used only when read_aks_from_key_vault = false)"
  type        = string
  default     = ""
}

variable "aks_use_admin_config" {
  description = "Use the AKS admin (client-cert) kubeconfig. Set false to authenticate via kubelogin (required once local accounts are disabled on the cluster)."
  type        = bool
  default     = true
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
# PostgreSQL (Azure Database for PostgreSQL Flexible Server) Configuration
# =============================================================================

variable "use_postgres_kv" {
  description = "Read PostgreSQL host/database/login from the handover Key Vault (published by azure/aurora)"
  type        = bool
  default     = true
}

variable "aurora_endpoint" {
  description = "PostgreSQL Flexible Server FQDN for Keycloak (used only when use_postgres_kv = false)"
  type        = string
  default     = ""
}

variable "postgresql_user" {
  description = "PostgreSQL admin user (fallback when not read from the Key Vault)"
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
# AGIC Ingress (replaces AWS ALB integration)
# =============================================================================

variable "enable_ingress" {
  description = "Create the AGIC Ingress that routes the Application Gateway to Keycloak. Set false to deploy Keycloak before App Gateway routing is desired."
  type        = bool
  default     = true
}

variable "appgw_ssl_cert_name" {
  description = "Name of the SSL certificate configured on the Application Gateway (AGIC appgw-ssl-certificate annotation). Leave empty for HTTP-only routing."
  type        = string
  default     = ""
}

variable "appgw_rewrite_rule_set_name" {
  description = "Name of the App Gateway rewrite rule set that injects the HSTS response header (created in azure/foundation). Applied only when appgw_ssl_cert_name is set. Must match azure/foundation app_gateway_rewrite_rule_set_name."
  type        = string
  default     = "security-response-headers"
}

variable "enable_backend_https" {
  description = "Serve Keycloak over TLS on 8443 and make AGIC use backend-protocol=https (azure-362 end-to-end TLS). Reads the backend cert/key that azure/foundation published to Key Vault. Requires azure/foundation app_gateway_enable_backend_https AND Temporal's toggle enabled in the same window — azure-362 is all-or-nothing."
  type        = bool
  default     = false
}

variable "appgw_backend_trusted_root_cert_name" {
  description = "Trusted Root Certificate name on the gateway (AGIC appgw-trusted-root-certificate annotation). Must match azure/foundation app_gateway_backend_trusted_root_cert_name."
  type        = string
  default     = "backend-e2e-tls"
}

variable "appgw_backend_hostname" {
  description = "Hostname AGIC presents to the backend (AGIC backend-hostname annotation); must match the backend cert CN/SAN. Must match azure/foundation app_gateway_backend_cert_common_name."
  type        = string
  default     = "backend.internal"
}

variable "enable_root_default_backend" {
  description = "Make Keycloak the App Gateway catch-all (spec.defaultBackend) so unmatched paths incl. root '/' return a real response with HSTS instead of a gateway 502. Only one ingress may own this per host; set false if a dedicated root service takes over."
  type        = bool
  default     = true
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
# URLs are derived using the pattern: https://{environment_name}.{domain_name}/keycloak
# Example: https://devops03.app-coe.com/keycloak
# NOTE: azure/foundation does not publish a domain, so domain_name is supplied
# here (the workflow passes vars.DOMAIN_NAME).
# =============================================================================

variable "domain_name" {
  description = "Base domain name for URL construction (e.g., app-coe.com). Required for realm management and ingress TLS."
  type        = string
  default     = ""
}

variable "enable_https" {
  description = "Whether to use HTTPS for derived URLs"
  type        = bool
  default     = true
}

# =============================================================================
# External OIDC Identity Provider Configuration
# =============================================================================

variable "sso_oidc_provider_id" {
  description = "Microsoft Entra tenant/directory ID used to build OIDC endpoint URLs"
  type        = string
  default     = "a1b2c3d4-1a2b-4c3d-9e8f-1234abcd5678"
}

variable "oidc_identity_provider_alias" {
  description = "Alias for external OIDC identity provider in Keycloak"
  type        = string
  default     = "accenture-oidc"
}

variable "oidc_identity_provider_display_name" {
  description = "Display name for external OIDC identity provider in Keycloak"
  type        = string
  default     = "Accenture ESO"
}

variable "oidc_identity_provider_client_id" {
  description = "OIDC application client ID for external identity provider"
  type        = string
  default     = "0f9e8d7c-6b5a-4321-a1b2-c3d4e5f67890"
}

variable "oidc_identity_provider_client_secret" {
  description = "OIDC application client secret for external identity provider"
  type        = string
  default     = "provider-client-secret-placeholder"
  sensitive   = true
}

variable "oidc_identity_provider_sync_mode" {
  description = "Keycloak identity provider sync mode (e.g., IMPORT, FORCE, LEGACY)"
  type        = string
  default     = "IMPORT"
}

variable "oidc_identity_provider_client_auth_method" {
  description = "Client authentication method used at OIDC token endpoint"
  type        = string
  default     = "client_secret_post"
}

variable "oidc_identity_provider_scopes" {
  description = "Additional scopes to request from the OIDC provider"
  type        = string
  default     = "access_as_user"
}
