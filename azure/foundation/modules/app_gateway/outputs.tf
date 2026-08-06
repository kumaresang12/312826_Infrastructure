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

output "rewrite_rule_set_name" {
  value       = var.rewrite_rule_set_name
  description = "Name of the security-headers rewrite rule set; ingresses reference it via appgw.ingress.kubernetes.io/rewrite-rule-set."
}

output "backend_https_enabled" {
  value       = var.enable_backend_https
  description = "Whether backend end-to-end TLS (azure-362) is enabled on this gateway."
}

output "backend_trusted_root_cert_name" {
  value       = var.enable_backend_https ? var.backend_trusted_root_cert_name : ""
  description = "Trusted Root Certificate name for AGIC ingresses (appgw.ingress.kubernetes.io/appgw-trusted-root-certificate)."
}

output "backend_cert_common_name" {
  value       = var.enable_backend_https ? var.backend_cert_common_name : ""
  description = "Backend certificate CN/SAN for AGIC ingresses (appgw.ingress.kubernetes.io/backend-hostname)."
}

output "backend_cert_pem" {
  value       = var.enable_backend_https ? tls_self_signed_cert.backend[0].cert_pem : ""
  description = "PEM public certificate the app-side TLS sidecar serves. Published to Key Vault for the platform modules."
  sensitive   = true
}

output "backend_cert_private_key_pem" {
  # PKCS#8 (BEGIN PRIVATE KEY): Keycloak/Quarkus rejects PKCS#1 and silently
  # falls back to a self-signed dev cert; nginx accepts PKCS#8 too.
  value       = var.enable_backend_https ? tls_private_key.backend[0].private_key_pem_pkcs8 : ""
  description = "PEM private key the app-side TLS sidecar serves. Published to Key Vault for the platform modules."
  sensitive   = true
}
