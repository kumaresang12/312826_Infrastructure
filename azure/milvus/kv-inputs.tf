# =============================================================================
# Milvus Module - Handover Inputs from Key Vault (Azure)
# =============================================================================
# Replaces the AWS milvus ssm-inputs.tf (which read /${env}/riai/eks/*,
# /network/*, /vpc/*, /alb/*, /environment/* via data "aws_ssm_parameter").
# Milvus only needs the AKS coordinates that azure/foundation published to the
# shared Key Vault; it has no database or Keycloak dependency.
#
# Secret-name convention (azure/parameter-store):
#   ${environment_name}-${client_id}-<category>-<key>   (AWS "eks" -> "aks")
#
# NOTE: unlike AWS (foundation published /environment/domain_name), the Azure
# foundation does not publish a domain, so domain_name is supplied via variable.
# =============================================================================

locals {
  kv_aks_prefix = "${var.environment_name}-${var.client_id}-aks"

  aks_input_keys = var.read_aks_from_key_vault ? {
    cluster_name   = "${local.kv_aks_prefix}-cluster-name"
    resource_group = "${local.kv_aks_prefix}-resource-group"
  } : {}
}

# Shared handover Key Vault (also used by kv-outputs.tf).
data "azurerm_key_vault" "handover" {
  name                = var.key_vault_name
  resource_group_name = var.key_vault_resource_group_name
}

data "azurerm_key_vault_secret" "aks" {
  for_each = local.aks_input_keys

  name         = each.value
  key_vault_id = data.azurerm_key_vault.handover.id
}

# -----------------------------------------------------------------------------
# Resolved Inputs
# -----------------------------------------------------------------------------
locals {
  # AKS coordinates for the kubernetes/helm/kubectl providers (main.tf) and the
  # optional dedicated node pool (node-pool.tf).
  aks_cluster_name   = var.read_aks_from_key_vault ? data.azurerm_key_vault_secret.aks["cluster_name"].value : var.aks_cluster_name_override
  aks_resource_group = var.read_aks_from_key_vault ? data.azurerm_key_vault_secret.aks["resource_group"].value : var.aks_resource_group_override

  # Resource group + location for the Milvus Storage Account. Defaults to the
  # AKS cluster's resource group when a dedicated one isn't provided.
  storage_resource_group_name = var.storage_resource_group_name != "" ? var.storage_resource_group_name : local.aks_resource_group

  # =============================================================================
  # Dynamic URL Derivation (parallels the AWS ssm-inputs.tf locals)
  # Pattern: https://{environment_name}.{domain_name}/milvus
  # =============================================================================
  resolved_domain_name = var.domain_name
  url_protocol         = var.enable_https ? "https" : "http"

  environment_base_url = (
    local.resolved_domain_name != ""
    ? "${local.url_protocol}://${var.environment_name}.${local.resolved_domain_name}"
    : ""
  )

  # Milvus external URL (published for reference; Milvus is normally consumed
  # in-cluster over gRPC, so no ingress is created).
  milvus_external_url = local.resolved_domain_name != "" ? "${local.environment_base_url}/milvus" : ""
}
