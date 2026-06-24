# =============================================================================
# Foundation Module - Outputs (Azure)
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

# AKS (parallels eks_* outputs)
output "aks_cluster_id" {
  value = module.aks.cluster_id
}

output "aks_cluster_name" {
  value = module.aks.cluster_name
}

output "aks_cluster_fqdn" {
  value = module.aks.cluster_fqdn
}

output "aks_oidc_issuer_url" {
  value = module.aks.oidc_issuer_url
}

output "aks_node_resource_group" {
  value = module.aks.node_resource_group
}

output "aks_kubelet_identity_object_id" {
  value = module.aks.kubelet_identity_object_id
}

output "aks_kubelet_identity_client_id" {
  value = module.aks.kubelet_identity_client_id
}

output "aks_cluster_identity_principal_id" {
  value = module.aks.cluster_identity_principal_id
}

# Container Insights
output "log_analytics_workspace_id" {
  value = local.effective_log_analytics_workspace_id
}

# Application Gateway (parallels alb_* outputs)
output "app_gateway_enabled" {
  value = var.enable_application_gateway
}

output "app_gateway_id" {
  value = var.enable_application_gateway ? module.app_gateway[0].id : null
}

output "app_gateway_public_ip" {
  value = var.enable_application_gateway ? module.app_gateway[0].public_ip_address : null
}

# Azure Files (parallels efs_* outputs)
output "file_share_enabled" {
  value = var.enable_file_share
}

output "file_share_storage_account_name" {
  value = var.enable_file_share ? module.file_share[0].storage_account_name : null
}

output "file_share_primary_file_host" {
  value = var.enable_file_share ? module.file_share[0].primary_file_host : null
}

output "file_share_name" {
  value = var.enable_file_share ? module.file_share[0].share_name : null
}

# Sample Workload Identity
output "sample_workload_identity_client_id" {
  value = (var.create_sample_workload_identity && var.enable_workload_identity) ? azurerm_user_assigned_identity.sample[0].client_id : null
}

output "next_steps" {
  value = <<-EOT
    Foundation deployed.
      1. Get kubeconfig:   az aks get-credentials -g ${local.rg_name} -n ${module.aks.cluster_name}
      2. AGIC ingress:     create Ingress objects with ingressClassName: azure-application-gateway
      3. Azure Files:      mount via the file.csi.azure.com CSI driver (account ${var.enable_file_share ? local.storage_account_name : "<disabled>"}, share ${local.file_share_name})
      4. Workload Identity: federate UAMIs to ServiceAccounts using OIDC issuer ${module.aks.oidc_issuer_url}
    Downstream modules read foundation coordinates from Key Vault '${var.key_vault_name}'.
  EOT
}
