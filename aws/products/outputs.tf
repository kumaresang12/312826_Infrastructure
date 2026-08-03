# =============================================================================
# Outputs for Products Module
# =============================================================================

output "environment_name" {
  description = "Environment name"
  value       = var.environment_name
}

output "environment_type" {
  description = "Environment type (sandbox, development, production)"
  value       = var.environment_type
}

# =============================================================================
# Enabled Products Summary
# =============================================================================

output "enabled_products" {
  description = "List of enabled products"
  value = compact([
    var.enable_canvas ? "canvas" : "",
    var.enable_control_plane ? "control-plane" : "",
    var.enable_enterprise_memory ? "enterprise-memory" : "",
    var.enable_integration_hub ? "integration-hub" : "",
    var.enable_tools ? "tools" : "",
  ])
}

# =============================================================================
# Canvas Outputs (conditional)
# =============================================================================

output "canvas_enabled" {
  description = "Whether Canvas is enabled"
  value       = var.enable_canvas
}

output "canvas_url" {
  description = "Canvas application URL"
  value       = var.enable_canvas ? module.canvas[0].canvas_url : null
  sensitive   = true
}

output "canvas_keycloak_issuer_url" {
  description = "Keycloak OIDC issuer URL for Canvas"
  value       = var.enable_canvas ? module.canvas[0].keycloak_issuer_url : null
  sensitive   = true
}

# =============================================================================
# Control Plane Outputs (conditional)
# =============================================================================

output "control_plane_enabled" {
  description = "Whether Control Plane is enabled"
  value       = var.enable_control_plane
}

output "control_plane_url" {
  description = "Control Plane web application URL"
  value       = var.enable_control_plane ? module.control_plane[0].control_plane_url : null
  sensitive   = true
}

output "control_plane_keycloak_client_id" {
  description = "Keycloak client ID for Control Plane web"
  value       = var.enable_control_plane ? module.control_plane[0].keycloak_client_id : null
}

output "control_plane_keycloak_backend_client_id" {
  description = "Keycloak client ID for Control Plane Backend"
  value       = var.enable_control_plane ? module.control_plane[0].keycloak_backend_client_id : null
}

output "control_plane_keycloak_issuer_url" {
  description = "Keycloak OIDC issuer URL for Control Plane"
  value       = var.enable_control_plane ? module.control_plane[0].keycloak_issuer_url : null
  sensitive   = true
}

# =============================================================================
# Enterprise Memory Outputs (conditional)
# =============================================================================

output "enterprise_memory_enabled" {
  description = "Whether Enterprise Memory is enabled"
  value       = var.enable_enterprise_memory
}

output "enterprise_memory_url" {
  description = "Enterprise Memory application URL"
  value       = var.enable_enterprise_memory ? module.enterprise_memory[0].enterprise_memory_url : null
  sensitive   = true
}

output "enterprise_memory_keycloak_issuer_url" {
  description = "Keycloak OIDC issuer URL for Enterprise Memory"
  value       = var.enable_enterprise_memory ? module.enterprise_memory[0].keycloak_issuer_url : null
  sensitive   = true
}

# =============================================================================
# Integration Hub Outputs (conditional)
# =============================================================================

output "integration_hub_enabled" {
  description = "Whether Integration Hub is enabled"
  value       = var.enable_integration_hub
}

output "integration_hub_url" {
  description = "Integration Hub application URL"
  value       = var.enable_integration_hub ? module.integration_hub[0].integration_hub_url : null
  sensitive   = true
}

output "integration_hub_keycloak_issuer_url" {
  description = "Keycloak OIDC issuer URL for Integration Hub"
  value       = var.enable_integration_hub ? module.integration_hub[0].keycloak_issuer_url : null
  sensitive   = true
}

# =============================================================================
# Keycloak Configuration (for reference)
# =============================================================================

output "keycloak_realm" {
  description = "Keycloak realm name"
  value       = local.keycloak_realm_name
  sensitive   = true
}

output "keycloak_url" {
  description = "Keycloak external URL"
  value       = local.keycloak_external_url
  sensitive   = true
}

# =============================================================================
# Canvas Module Aurora Database Outputs
# =============================================================================

output "canvas_db_namespace" {
  description = "Kubernetes namespace where Canvas DB is deployed"
  value       = var.enable_canvas ? module.canvas[0].canvas_db_namespace : null
}

output "canvas_database_names" {
  description = "Canvas database names by logical key"
  value       = var.enable_canvas ? module.canvas[0].ssm_canvas_db_name_paths : null
}

output "canvas_database_host" {
  description = "Canvas database host (Aurora endpoint)"
  value       = var.enable_canvas ? local.aurora_endpoint : null
  sensitive   = true
}

output "canvas_database_port" {
  description = "Canvas database port"
  value       = var.enable_canvas ? var.postgresql_port : null
}

output "canvas_database_users" {
  description = "SSM parameter paths for canvas database usernames"
  value       = var.enable_canvas ? module.canvas[0].ssm_canvas_db_user_paths : null
}

output "canvas_database_passwords" {
  description = "SSM parameter paths for canvas database passwords"
  value       = var.enable_canvas ? module.canvas[0].ssm_canvas_db_password_paths : null
  sensitive   = true
}

# =============================================================================
# Enterprise Memory Aurora Database Outputs
# =============================================================================

output "enterprisememory_db_namespace" {
  description = "Kubernetes namespace where Enterprise Memory DB is deployed"
  value       = var.enable_enterprise_memory ? module.enterprise_memory[0].enterprisememory_db_namespace : null
}

output "enterprisememory_database_names" {
  description = "Enterprise Memory database names by logical key"
  value       = var.enable_enterprise_memory ? module.enterprise_memory[0].ssm_enterprisememory_db_name_paths : null
}

output "enterprisememory_database_host" {
  description = "Enterprise Memory database host (Aurora endpoint)"
  value       = var.enable_enterprise_memory ? local.aurora_endpoint : null
  sensitive   = true
}

output "enterprisememory_database_port" {
  description = "Enterprise Memory database port"
  value       = var.enable_enterprise_memory ? var.postgresql_port : null
}

output "enterprisememory_database_users" {
  description = "SSM parameter paths for Enterprise Memory database usernames"
  value       = var.enable_enterprise_memory ? module.enterprise_memory[0].ssm_enterprisememory_db_user_paths : null
}

output "enterprisememory_database_passwords" {
  description = "SSM parameter paths for Enterprise Memory database passwords"
  value       = var.enable_enterprise_memory ? module.enterprise_memory[0].ssm_enterprisememory_db_password_paths : null
  sensitive   = true
}

# =============================================================================
# Integration Hub Aurora Database Outputs
# =============================================================================

output "integration_hub_db_namespace" {
  description = "Kubernetes namespace where Integration Hub DB is deployed"
  value       = var.enable_integration_hub ? module.integration_hub[0].integration_hub_db_namespace : null
}
output "integrationhub_database_names" {
  description = "Integration Hub database names by logical key"
  value       = var.enable_integration_hub ? module.integration_hub[0].ssm_integrationhub_db_name_paths : null
}

output "integrationhub_database_host" {
  description = "Integration Hub database host (Aurora endpoint)"
  value       = var.enable_integration_hub ? local.aurora_endpoint : null
  sensitive   = true
}

output "integrationhub_database_port" {
  description = "Integration Hub database port"
  value       = var.enable_integration_hub ? var.postgresql_port : null
}

output "integrationhub_database_users" {
  description = "SSM parameter paths for Integration Hub database usernames"
  value       = var.enable_integration_hub ? module.integration_hub[0].ssm_integrationhub_db_user_paths : null
}

output "integrationhub_database_passwords" {
  description = "SSM parameter paths for Integration Hub database passwords"
  value       = var.enable_integration_hub ? module.integration_hub[0].ssm_integrationhub_db_password_paths : null
  sensitive   = true
}

# =============================================================================
# Tools Aurora Database Outputs
# =============================================================================

output "tools_db_namespace" {
  description = "Kubernetes namespace where Tools DB is deployed"
  value       = var.enable_tools ? module.tools[0].tools_db_namespace : null
}

output "tools_database_names" {
  description = "SSM parameter paths for Tools database names"
  value       = var.enable_tools ? module.tools[0].ssm_tools_db_name_paths : null
}

output "tools_database_host" {
  description = "Tools database host (Aurora endpoint)"
  value       = var.enable_tools ? module.tools[0].tools_database_host : null
  sensitive   = true
}

output "tools_database_port" {
  description = "Tools database port"
  value       = var.enable_tools ? module.tools[0].tools_database_port : null
}

output "tools_database_users" {
  description = "SSM parameter paths for Tools database usernames"
  value       = var.enable_tools ? module.tools[0].ssm_tools_db_user_paths : null
}

output "tools_database_passwords" {
  description = "SSM parameter paths for Tools database passwords"
  value       = var.enable_tools ? module.tools[0].ssm_tools_db_password_paths : null
  sensitive   = true
}