# =============================================================================
# Foundation Module - Handover Outputs to Key Vault (Azure)
# =============================================================================
# Replaces the AWS foundation handover (ssm-outputs.tf, /${env}/riai/eks/*,
# /efs/*, /alb/*, /environment/*). Foundation is an upstream module for the
# platform components (keycloak, milvus, temporal, ...): it publishes the AKS,
# Application Gateway and Azure Files coordinates to the shared Key Vault.
#
# Secret-name convention (see azure/parameter-store/README.md):
#   ${environment_name}-${client_id}-<category>-<key>
# AWS category "eks" maps to Azure "aks"; "alb" maps to "app-gateway".
# =============================================================================

locals {
  kv_output_prefix = "${var.environment_name}-${var.client_id}"

  # Always-present AKS coordinates (parallels /${env}/riai/eks/*).
  handover_values_aks = {
    "aks/cluster_name"            = module.aks.cluster_name
    "aks/cluster_id"              = module.aks.cluster_id
    "aks/cluster_fqdn"            = module.aks.cluster_fqdn
    "aks/oidc_issuer_url"         = module.aks.oidc_issuer_url
    "aks/kubelet_identity_id"     = module.aks.kubelet_identity_object_id
    "aks/node_resource_group"     = module.aks.node_resource_group
    "aks/resource_group"          = local.rg_name
    "environment/name"            = var.environment_name
    "environment/type"            = var.environment_type
    "environment/location"        = var.location
    "environment/subscription_id" = data.azurerm_subscription.current.subscription_id
  }

  # Application Gateway coordinates (parallels /${env}/riai/alb/*).
  handover_values_appgw = var.enable_application_gateway ? {
    "app-gateway/id"        = module.app_gateway[0].id
    "app-gateway/name"      = module.app_gateway[0].name
    "app-gateway/public_ip" = module.app_gateway[0].public_ip_address
  } : {}

  # Backend end-to-end TLS material (azure-362). The self-signed backend cert +
  # key are consumed by the platform TLS sidecars (keycloak/temporal), which
  # read them from Key Vault; the cert name / hostname drive the AGIC ingress
  # annotations (appgw-trusted-root-certificate / backend-hostname).
  handover_values_appgw_tls = var.enable_application_gateway && var.app_gateway_enable_backend_https ? {
    "app-gateway/backend_trusted_root_cert_name" = module.app_gateway[0].backend_trusted_root_cert_name
    "app-gateway/backend_cert_common_name"       = module.app_gateway[0].backend_cert_common_name
    "app-gateway/backend_cert_pem"               = module.app_gateway[0].backend_cert_pem
    "app-gateway/backend_cert_key_pem"           = module.app_gateway[0].backend_cert_private_key_pem
  } : {}

  # Azure Files coordinates (parallels /${env}/riai/efs/*).
  handover_values_files = var.enable_file_share ? {
    "files/storage_account_name" = module.file_share[0].storage_account_name
    "files/primary_file_host"    = module.file_share[0].primary_file_host
    "files/share_name"           = module.file_share[0].share_name
  } : {}

  # Log Analytics (parallels CloudWatch log group reference).
  handover_values_law = var.enable_container_insights ? {
    "aks/log_analytics_workspace_id" = local.effective_log_analytics_workspace_id
  } : {}

  handover_values = merge(
    local.handover_values_aks,
    local.handover_values_appgw,
    local.handover_values_appgw_tls,
    local.handover_values_files,
    local.handover_values_law,
  )

  # Flatten to valid Key Vault secret names ("/" and "_" -> "-").
  handover_secret_names = var.publish_handover_outputs ? {
    for path, value in local.handover_values :
    path => replace(replace("${local.kv_output_prefix}-${path}", "/", "-"), "_", "-")
  } : {}
}

resource "azurerm_key_vault_secret" "handover" {
  for_each = local.handover_secret_names

  key_vault_id = data.azurerm_key_vault.handover.id
  name         = each.value
  value        = local.handover_values[each.key]
  content_type = "text/plain"
  tags         = local.common_tags
}
