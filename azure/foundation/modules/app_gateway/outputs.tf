# =============================================================================
# Foundation / Application Gateway submodule - Outputs
# =============================================================================

output "id" {
  value = azurerm_application_gateway.main.id
}

output "name" {
  value = azurerm_application_gateway.main.name
}

output "public_ip_id" {
  value = azurerm_public_ip.agw.id
}

output "public_ip_address" {
  value = azurerm_public_ip.agw.ip_address
}

output "waf_policy_id" {
  value = var.enable_waf ? azurerm_web_application_firewall_policy.agw[0].id : ""
}
