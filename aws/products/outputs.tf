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
    var.enable_marketplace ? "marketplace" : "",
    var.enable_canvas ? "canvas" : "",
    var.enable_canvas_ide ? "canvas-ide" : "",
    var.enable_control_tower ? "control-tower" : "",
    var.enable_enterprise_memory ? "enterprise-memory" : "",
    var.enable_integration_hub ? "integration-hub" : "",
    var.enable_ump ? "ump" : "",
  ])
}

# =============================================================================
# Marketplace Outputs (conditional)
# =============================================================================

output "marketplace_enabled" {
  description = "Whether Marketplace is enabled"
  value       = var.enable_marketplace
}

output "marketplace_keycloak_client_id" {
  description = "Keycloak client ID for Marketplace"
  value       = var.enable_marketplace ? module.marketplace[0].keycloak_client_id : null
}

output "marketplace_url" {
  description = "Marketplace application URL"
  value       = var.enable_marketplace ? module.marketplace[0].marketplace_url : null
}

output "marketplace_keycloak_issuer_url" {
  description = "Keycloak OIDC issuer URL for Marketplace"
  value       = var.enable_marketplace ? module.marketplace[0].keycloak_issuer_url : null
  sensitive   = true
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
}

output "canvas_keycloak_issuer_url" {
  description = "Keycloak OIDC issuer URL for Canvas"
  value       = var.enable_canvas ? module.canvas[0].keycloak_issuer_url : null
  sensitive   = true
}

# =============================================================================
# Canvas IDE Outputs (conditional)
# =============================================================================

output "canvas_ide_enabled" {
  description = "Whether Canvas IDE is enabled"
  value       = var.enable_canvas_ide
}

output "canvas_ide_vscode_uploads_bucket" {
  description = "S3 bucket name for Canvas IDE VSCode uploads"
  value       = var.enable_canvas_ide ? module.canvas_ide[0].vscode_uploads_bucket : null
}

output "canvas_ide_irsa_role_arn" {
  description = "IAM role ARN for Canvas IDE IRSA"
  value       = var.enable_canvas_ide ? module.canvas_ide[0].irsa_role_arn : null
}

# =============================================================================
# Control Tower Outputs (conditional)
# =============================================================================

output "control_tower_enabled" {
  description = "Whether Control Tower is enabled"
  value       = var.enable_control_tower
}

output "control_tower_url" {
  description = "Control Tower application URL"
  value       = var.enable_control_tower ? module.control_tower[0].control_tower_url : null
}

output "control_tower_keycloak_issuer_url" {
  description = "Keycloak OIDC issuer URL for Control Tower"
  value       = var.enable_control_tower ? module.control_tower[0].keycloak_issuer_url : null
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
}

output "integration_hub_keycloak_issuer_url" {
  description = "Keycloak OIDC issuer URL for Integration Hub"
  value       = var.enable_integration_hub ? module.integration_hub[0].keycloak_issuer_url : null
  sensitive   = true
}

# =============================================================================
# UMP Outputs (conditional)
# =============================================================================

output "ump_enabled" {
  description = "Whether UMP is enabled"
  value       = var.enable_ump
}

output "ump_url" {
  description = "UMP application URL"
  value       = var.enable_ump ? module.ump[0].ump_url : null
}

output "ump_keycloak_issuer_url" {
  description = "Keycloak OIDC issuer URL for UMP"
  value       = var.enable_ump ? module.ump[0].keycloak_issuer_url : null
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

output "canvas_namespace" {
  description = "Kubernetes namespace where Canvas is deployed"
  value       = var.enable_canvas ? module.canvas[0].canvas_namespace : null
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

output "canvas_database_urls" {
  description = "Canvas database connection URLs by logical key"
  value = {
    for k, v in var.canvas_databases :
    k => "postgresql://${v.db_user}:${(try(v.db_password, "") != "" ? v.db_password : random_password.tools_db_passwords[k].result)}@${local.aurora_endpoint}:${var.postgresql_port}/${v.database_name}?sslmode=${var.postgresql_ssl_mode}"
  }
  sensitive = true
}


# =============================================================================
# Control Tower Aurora Database Outputs
# =============================================================================

output "controltower_namespace" {
  description = "Kubernetes namespace where Control Tower is deployed"
  value       = var.enable_control_tower ? module.controltower[0].controltower_namespace : null
}

output "controltower_database_names" {
  description = "Control Tower database names by logical key"
  value       = var.enable_control_tower ? module.controltower[0].ssm_controltower_db_name_paths : null
}

output "controltower_database_host" {
  description = "Control Tower database host (Aurora endpoint)"
  value       = var.enable_control_tower ? local.aurora_endpoint : null
  sensitive   = true
}

output "controltower_database_port" {
  description = "Control Tower database port"
  value       = var.enable_control_tower ? var.postgresql_port : null
}

output "controltower_database_users" {
  description = "SSM parameter paths for Control Tower database usernames"
  value       = var.enable_control_tower ? module.controltower[0].ssm_controltower_db_user_paths : null
}

output "controltower_database_passwords" {
  description = "SSM parameter paths for Control Tower database passwords"
  value       = var.enable_control_tower ? module.controltower[0].ssm_controltower_db_password_paths : null
  sensitive   = true
}

output "controltower_database_urls" {
  description = "Control Tower database connection URLs by logical key"
  value = {
    for k, v in var.controltower_databases :
    k => "postgresql://${v.db_user}:${(try(v.db_password, "") != "" ? v.db_password : random_password.tools_db_passwords[k].result)}@${local.aurora_endpoint}:${var.postgresql_port}/${v.database_name}?sslmode=${var.postgresql_ssl_mode}"
  }
  sensitive = true
}

# =============================================================================
# Enterprise Memory Aurora Database Outputs
# =============================================================================

output "enterprisememory_namespace" {
  description = "Kubernetes namespace where Enterprise Memory is deployed"
  value       = var.enable_enterprise_memory ? module.enterprisememory[0].enterprisememory_namespace : null
}

output "enterprisememory_database_names" {
  description = "Enterprise Memory database names by logical key"
  value       = var.enable_enterprise_memory ? module.enterprisememory[0].ssm_enterprisememory_db_name_paths : null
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
  value       = var.enable_enterprise_memory ? module.enterprisememory[0].ssm_enterprisememory_db_user_paths : null
}

output "enterprisememory_database_passwords" {
  description = "SSM parameter paths for Enterprise Memory database passwords"
  value       = var.enable_enterprise_memory ? module.enterprisememory[0].ssm_enterprisememory_db_password_paths : null
  sensitive   = true
}

output "enterprisememory_database_urls" {
  description = "Enterprise Memory database connection URLs by logical key"
  value = {
    for k, v in var.enterprisememory_databases :
    k => "postgresql://${v.db_user}:${(try(v.db_password, "") != "" ? v.db_password : random_password.tools_db_passwords[k].result)}@${local.aurora_endpoint}:${var.postgresql_port}/${v.database_name}?sslmode=${var.postgresql_ssl_mode}"
  }
  sensitive = true
}

# =============================================================================
# Integration Hub Aurora Database Outputs
# =============================================================================

output "integrationhub_namespace" {
  description = "Kubernetes namespace where Integration Hub is deployed"
  value       = var.enable_integration_hub ? module.integrationhub[0].integrationhub_namespace : null
}

output "integrationhub_database_names" {
  description = "Integration Hub database names by logical key"
  value       = var.enable_integration_hub ? module.integrationhub[0].ssm_integrationhub_db_name_paths : null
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
  value       = var.enable_integration_hub ? module.integrationhub[0].ssm_integrationhub_db_user_paths : null
}

output "integrationhub_database_passwords" {
  description = "SSM parameter paths for Integration Hub database passwords"
  value       = var.enable_integration_hub ? module.integrationhub[0].ssm_integrationhub_db_password_paths : null
  sensitive   = true
}

output "integrationhub_database_urls" {
  description = "Integration Hub database connection URLs by logical key"
  value = {
    for k, v in var.integrationhub_databases :
    k => "postgresql://${v.db_user}:${(try(v.db_password, "") != "" ? v.db_password : random_password.tools_db_passwords[k].result)}@${local.aurora_endpoint}:${var.postgresql_port}/${v.database_name}?sslmode=${var.postgresql_ssl_mode}"
  }
  sensitive = true
}

# =============================================================================
# Tools Aurora Database Outputs
# =============================================================================

output "tools_namespace" {
  description = "Kubernetes namespace where Tools is deployed"
  value       = var.enable_tools ? kubernetes_namespace.tools.metadata[0].name : null
}

output "tools_database_names" {
  description = "SSM parameter paths for Tools database names"
  value       = var.enable_tools ? { for k, v in aws_ssm_parameter.tools_db_name : k => v.name } : null
}

output "tools_database_host" {
  description = "Tools database host (Aurora endpoint)"
  value       = var.enable_tools ? local.aurora_endpoint : null
  sensitive   = true
}

output "tools_database_port" {
  description = "Tools database port"
  value       = var.enable_tools ? var.postgresql_port : null
}

output "tools_database_users" {
  description = "SSM parameter paths for Tools database usernames"
  value       = var.enable_tools ? { for k, v in aws_ssm_parameter.tools_db_user : k => v.name } : null
}

output "tools_database_passwords" {
  description = "SSM parameter paths for Tools database passwords"
  value       = var.enable_tools ? { for k, v in aws_ssm_parameter.tools_db_password : k => v.name } : null
  sensitive   = true
}

output "tools_database_urls" {
  description = "Tools database connection URLs by logical key"
  value = var.enable_tools ? {
    for k, v in var.tools_databases :
    k => "postgresql://${v.db_user}:${(try(v.db_password, "") != "" ? v.db_password : random_password.tools_db_passwords[k].result)}@${local.aurora_endpoint}:${var.postgresql_port}/${v.database_name}?sslmode=${var.postgresql_ssl_mode}"
  } : null
  sensitive = true
}