# =============================================================================
# Aurora Module - Outputs (Azure)
# =============================================================================

# Environment
output "resource_group_name" {
  value = local.rg_name
}

output "location" {
  value = local.rg_location
}

output "subscription_id" {
  value = data.azurerm_subscription.current.subscription_id
}

# Server (parallels cluster_* outputs)
output "server_id" {
  value = azurerm_postgresql_flexible_server.main.id
}

output "server_name" {
  value = azurerm_postgresql_flexible_server.main.name
}

# Writer endpoint (parallels cluster_endpoint)
output "fqdn" {
  value = azurerm_postgresql_flexible_server.main.fqdn
}

output "port" {
  value = 5432
}

output "database_name" {
  value = var.database_name
}

output "administrator_login" {
  value     = var.administrator_login
  sensitive = true
}

output "postgresql_version" {
  value = azurerm_postgresql_flexible_server.main.version
}

# Read replicas (parallels reader_endpoint)
output "replica_fqdns" {
  value = [for r in azurerm_postgresql_flexible_server.replica : r.fqdn]
}

# Private DNS zone
output "private_dns_zone_id" {
  value = local.effective_private_dns_zone_id
}

# Network (for reference)
output "db_subnet_id" {
  value     = local.resolved_db_subnet_id
  sensitive = true
}

output "next_steps" {
  value = <<-EOT
    PostgreSQL Flexible Server deployed (private access).
      Host:     ${azurerm_postgresql_flexible_server.main.fqdn}
      Port:     5432 (SSL required: ${var.require_secure_transport})
      Database: ${var.database_name}
      Admin:    ${var.administrator_login}
    Reachable only from within the VNet (or peered/hub networks). Downstream
    modules read connection details from Key Vault '${var.key_vault_name}'
    under prefix '${var.environment_name}-${var.client_id}-postgres-*'.
  EOT
}
