# =============================================================================
# OPA Module - Handover Outputs to Key Vault (Azure)
# =============================================================================
# Replaces the AWS opa ssm-outputs.tf (/${env}/riai/opa/*, plus the KMS-encrypted
# SecureString bearer token). Publishes the OPA service coordinates and the
# bearer token to the shared Key Vault for downstream services.
#
# Secret-name convention (azure/parameter-store):
#   ${environment_name}-${client_id}-opa-<key>
# =============================================================================

locals {
  opa_ns   = kubernetes_namespace.opa.metadata[0].name
  opa_host = "opa.${local.opa_ns}.svc.cluster.local"

  # Non-sensitive handover coordinates.
  opa_handover_base = {
    "opa/namespace"              = local.opa_ns
    "opa/host"                   = local.opa_host
    "opa/port"                   = "8181"
    "opa/endpoint"               = "http://${local.opa_host}:8181"
    "opa/storage_account_name"   = local.opa_storage_account_name
    "opa/storage_container_name" = local.opa_storage_container
    "opa/bundle_name"            = var.opa_bundle_name
  }

  opa_handover_urls = local.opa_external_url != "" ? {
    "opa/external_url" = local.opa_external_url
  } : {}

  opa_handover_values = merge(
    local.opa_handover_base,
    local.opa_handover_urls,
  )

  opa_handover_secret_names = var.publish_handover_outputs ? {
    for path, value in local.opa_handover_values :
    path => replace(replace("${local.kv_prefix}-${path}", "/", "-"), "_", "-")
  } : {}
}

resource "azurerm_key_vault_secret" "handover" {
  for_each = local.opa_handover_secret_names

  key_vault_id = data.azurerm_key_vault.handover.id
  name         = each.value
  value        = local.opa_handover_values[each.key]
  content_type = "text/plain"
  tags         = local.common_tags
}

# Bearer token as a dedicated Key Vault secret (parallels the AWS SecureString
# /${env}/riai/opa/bearer_token). Rotation-safe: a manually rotated value is not
# reverted by a later apply.
resource "azurerm_key_vault_secret" "opa_bearer_token" {
  count = var.publish_handover_outputs ? 1 : 0

  key_vault_id = data.azurerm_key_vault.handover.id
  name         = "${local.kv_prefix}-opa-bearer-token"
  value        = local.opa_bearer_token_value
  content_type = "text/plain"
  tags         = local.common_tags

  lifecycle {
    ignore_changes = [value]
  }
}
