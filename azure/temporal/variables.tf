# =============================================================================
# Temporal Module - Variables (Azure)
# =============================================================================
# Azure-flavored mirror of aws/temporal/variables.tf. AWS-specific variables
# (aws_region, eks_cluster_name, alb_*, autoscaling_group_name, vpc_id, ALB
# health-check tunables, rds_ca_cert_url) are replaced by their Azure
# equivalents (subscription, Key Vault handover, AKS access toggle, AGIC ingress).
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
  description = "Azure region (accepted for workflow parity; Temporal runs on the existing AKS cluster and creates no regional resources)."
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
  description = "Publish Temporal handover secrets (namespace, endpoints, URLs) to the Key Vault"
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
# Temporal Configuration
# =============================================================================

variable "temporal_namespace" {
  description = "Kubernetes namespace for Temporal"
  type        = string
  default     = "temporal"
}

variable "temporal_release_name" {
  description = "Helm release name for Temporal"
  type        = string
  default     = "temporal"
}

variable "temporal_chart_version" {
  description = "Version of the Temporal Helm chart to deploy"
  type        = string
  default     = "1.1.1"
}

variable "temporal_frontend_port" {
  description = "Temporal frontend service port"
  type        = number
  default     = 7233
}

variable "temporal_web_port" {
  description = "Temporal web UI service port"
  type        = number
  default     = 8080
}

variable "temporal_server_replicas" {
  description = "Number of Temporal server replicas"
  type        = number
  default     = 1
}

variable "temporal_default_retention" {
  description = "Default retention period for Temporal workflows"
  type        = string
  default     = "3d"
}

# =============================================================================
# Temporal Resource Configuration
# =============================================================================

# --- Temporal History ---
variable "temporal_history_cpu_request" {
  description = "CPU request for Temporal history pods"
  type        = string
  default     = "100m"
}

variable "temporal_history_cpu_limit" {
  description = "CPU limit for Temporal history pods"
  type        = string
  default     = "100m"
}

variable "temporal_history_memory_request" {
  description = "Memory request for Temporal history pods"
  type        = string
  default     = "512Mi"
}

variable "temporal_history_memory_limit" {
  description = "Memory limit for Temporal history pods"
  type        = string
  default     = "512Mi"
}

# --- Temporal Frontend ---
variable "temporal_frontend_cpu_request" {
  description = "CPU request for Temporal frontend pods"
  type        = string
  default     = "50m"
}

variable "temporal_frontend_cpu_limit" {
  description = "CPU limit for Temporal frontend pods"
  type        = string
  default     = "50m"
}

variable "temporal_frontend_memory_request" {
  description = "Memory request for Temporal frontend pods"
  type        = string
  default     = "128Mi"
}

variable "temporal_frontend_memory_limit" {
  description = "Memory limit for Temporal frontend pods"
  type        = string
  default     = "128Mi"
}

# --- Temporal Matching ---
variable "temporal_matching_cpu_request" {
  description = "CPU request for Temporal matching pods"
  type        = string
  default     = "50m"
}

variable "temporal_matching_cpu_limit" {
  description = "CPU limit for Temporal matching pods"
  type        = string
  default     = "50m"
}

variable "temporal_matching_memory_request" {
  description = "Memory request for Temporal matching pods"
  type        = string
  default     = "128Mi"
}

variable "temporal_matching_memory_limit" {
  description = "Memory limit for Temporal matching pods"
  type        = string
  default     = "192Mi"
}

# --- Temporal Worker ---
variable "temporal_worker_cpu_request" {
  description = "CPU request for Temporal worker pods"
  type        = string
  default     = "50m"
}

variable "temporal_worker_cpu_limit" {
  description = "CPU limit for Temporal worker pods"
  type        = string
  default     = "50m"
}

variable "temporal_worker_memory_request" {
  description = "Memory request for Temporal worker pods"
  type        = string
  default     = "128Mi"
}

variable "temporal_worker_memory_limit" {
  description = "Memory limit for Temporal worker pods"
  type        = string
  default     = "128Mi"
}

# --- Temporal Web ---
variable "temporal_web_cpu_request" {
  description = "CPU request for Temporal web pods"
  type        = string
  default     = "50m"
}

variable "temporal_web_cpu_limit" {
  description = "CPU limit for Temporal web pods"
  type        = string
  default     = "50m"
}

variable "temporal_web_memory_request" {
  description = "Memory request for Temporal web pods"
  type        = string
  default     = "64Mi"
}

variable "temporal_web_memory_limit" {
  description = "Memory limit for Temporal web pods"
  type        = string
  default     = "64Mi"
}

# --- Temporal Admin Tools ---
variable "temporal_admintools_cpu_request" {
  description = "CPU request for Temporal admin tools pods"
  type        = string
  default     = "50m"
}

variable "temporal_admintools_cpu_limit" {
  description = "CPU limit for Temporal admin tools pods"
  type        = string
  default     = "50m"
}

variable "temporal_admintools_memory_request" {
  description = "Memory request for Temporal admin tools pods"
  type        = string
  default     = "64Mi"
}

variable "temporal_admintools_memory_limit" {
  description = "Memory limit for Temporal admin tools pods"
  type        = string
  default     = "64Mi"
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
  description = "PostgreSQL Flexible Server FQDN for Temporal (used only when use_postgres_kv = false)"
  type        = string
  default     = ""
}

variable "postgresql_port" {
  description = "PostgreSQL port"
  type        = string
  default     = "5432"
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

variable "postgresql_ssl_enabled" {
  description = "Enable SSL/TLS for PostgreSQL connections (Flexible Server enforces require_secure_transport)"
  type        = bool
  default     = true
}

# =============================================================================
# Keycloak Configuration
# =============================================================================
# Keycloak external URL, admin user and realm name are read from the handover
# Key Vault (published by azure/keycloak). The admin password is passed from
# workflow secrets. The Temporal pipeline uses the keycloak/keycloak provider to
# create its own OIDC client in Keycloak.
# =============================================================================

variable "use_keycloak_kv" {
  description = "Read Keycloak external URL / admin user / realm name / realm URL from the handover Key Vault (published by azure/keycloak)"
  type        = bool
  default     = true
}

variable "keycloak_external_url" {
  description = "Keycloak external URL for provider authentication (used only when use_keycloak_kv = false)"
  type        = string
  default     = ""
}

variable "keycloak_admin_user" {
  description = "Keycloak admin username (used only when use_keycloak_kv = false)"
  type        = string
  default     = "admin"
}

variable "keycloak_admin_password" {
  description = "Keycloak admin password for provider authentication. Passed from workflow environment secrets."
  type        = string
  sensitive   = true
}

variable "keycloak_realm_name" {
  description = "Keycloak realm name / client alias (used only when use_keycloak_kv = false)"
  type        = string
  default     = ""
}

variable "keycloak_realm_url" {
  description = "Keycloak realm URL for authentication (used only when use_keycloak_kv = false)"
  type        = string
  default     = ""
}

variable "keycloak_client_id" {
  description = "Keycloak client ID for the Temporal OIDC client"
  type        = string
  default     = "temporal"
}

# =============================================================================
# AGIC Ingress (replaces AWS ALB integration)
# =============================================================================

variable "enable_ingress" {
  description = "Create the AGIC Ingress that routes the Application Gateway to Temporal Web. Set false to deploy Temporal before App Gateway routing is desired."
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
  description = "Front Temporal Web with a TLS-terminating proxy and make AGIC use backend-protocol=https (azure-362 end-to-end TLS). Reads the backend cert/key that azure/foundation published to Key Vault. Requires azure/foundation app_gateway_enable_backend_https AND Keycloak's toggle enabled in the same window — azure-362 is all-or-nothing."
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

# =============================================================================
# Dynamic URL Configuration
# =============================================================================
# URLs are derived using the pattern: https://{environment_name}.{domain_name}/temporal
# Example: https://devops03.app-coe.com/temporal
# NOTE: azure/foundation does not publish a domain, so domain_name is supplied
# here (the workflow passes vars.DOMAIN_NAME).
# =============================================================================

variable "domain_name" {
  description = "Base domain name for URL construction (e.g., app-coe.com). Required for SSO callbacks and ingress TLS."
  type        = string
  default     = ""
}

variable "enable_https" {
  description = "Whether to use HTTPS for derived URLs"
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
