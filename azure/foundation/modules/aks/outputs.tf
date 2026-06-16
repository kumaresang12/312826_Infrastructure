# =============================================================================
# Foundation / AKS submodule - Outputs
# =============================================================================

output "cluster_id" {
  value = azurerm_kubernetes_cluster.main.id
}

output "cluster_name" {
  value = azurerm_kubernetes_cluster.main.name
}

output "cluster_fqdn" {
  value = azurerm_kubernetes_cluster.main.fqdn
}

output "host" {
  value     = azurerm_kubernetes_cluster.main.kube_config[0].host
  sensitive = true
}

output "node_resource_group" {
  value = azurerm_kubernetes_cluster.main.node_resource_group
}

# Workload Identity (parallels EKS oidc_provider_url).
output "oidc_issuer_url" {
  value = try(azurerm_kubernetes_cluster.main.oidc_issuer_url, "")
}

# Control-plane SystemAssigned identity (parallels eks_cluster IAM role).
output "cluster_identity_principal_id" {
  value = azurerm_kubernetes_cluster.main.identity[0].principal_id
}

# kubelet identity (parallels eks_nodes IAM role) — used for AcrPull etc.
output "kubelet_identity_object_id" {
  value = azurerm_kubernetes_cluster.main.kubelet_identity[0].object_id
}

output "kubelet_identity_client_id" {
  value = azurerm_kubernetes_cluster.main.kubelet_identity[0].client_id
}

# AGIC add-on managed identity (needs RBAC on the App Gateway + subnet).
output "agic_identity_object_id" {
  value = try(azurerm_kubernetes_cluster.main.ingress_application_gateway[0].ingress_application_gateway_identity[0].object_id, "")
}

# Key Vault Secrets Provider add-on identity.
output "key_vault_secrets_provider_identity_object_id" {
  value = try(azurerm_kubernetes_cluster.main.key_vault_secrets_provider[0].secret_identity[0].object_id, "")
}
