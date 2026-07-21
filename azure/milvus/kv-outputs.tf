# =============================================================================
# Milvus Module - Handover Outputs to Key Vault (Azure)
# =============================================================================
# Replaces the AWS milvus ssm-outputs.tf (/${env}/riai/milvus/*). Publishes the
# Milvus service coordinates and object-storage account/container to the shared
# Key Vault for downstream application deployments (which connect over gRPC).
#
# Secret-name convention (azure/parameter-store):
#   ${environment_name}-${client_id}-milvus-<key>
# The AWS S3 bucket ARN / IAM role outputs are dropped (Azure uses a Storage
# Account name + container; no IRSA role).
# =============================================================================

locals {
  milvus_ns   = kubernetes_namespace.milvus.metadata[0].name
  milvus_host = "${var.milvus_release_name}.${local.milvus_ns}.svc.cluster.local"

  # Always-present coordinates.
  milvus_handover_base = {
    "milvus/namespace"               = local.milvus_ns
    "milvus/host"                    = local.milvus_host
    "milvus/port"                    = tostring(var.milvus_service_port)
    "milvus/endpoint"                = "${local.milvus_host}:${var.milvus_service_port}"
    "milvus/storage_account_name"    = local.milvus_storage_account_name
    "milvus/storage_container_name"  = local.milvus_storage_container
  }

  # URL coordinate only when a domain is resolved (parallels the AWS count gate).
  milvus_handover_urls = local.milvus_external_url != "" ? {
    "milvus/external_url" = local.milvus_external_url
  } : {}

  milvus_handover_values = merge(
    local.milvus_handover_base,
    local.milvus_handover_urls,
  )

  # Flatten to valid Key Vault secret names ("/" and "_" -> "-").
  milvus_handover_secret_names = var.publish_handover_outputs ? {
    for path, value in local.milvus_handover_values :
    path => replace(replace("${local.kv_prefix}-${path}", "/", "-"), "_", "-")
  } : {}
}

resource "azurerm_key_vault_secret" "handover" {
  for_each = local.milvus_handover_secret_names

  key_vault_id = data.azurerm_key_vault.handover.id
  name         = each.value
  value        = local.milvus_handover_values[each.key]
  content_type = "text/plain"
  tags         = local.common_tags
}
