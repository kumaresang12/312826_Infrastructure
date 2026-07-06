# =============================================================================
# Temporal Module - Handover Outputs to Key Vault (Azure)
# =============================================================================
# Replaces the AWS temporal ssm-outputs.tf (/${env}/riai/temporal/*). Publishes
# the Temporal service coordinates and external URL to the shared Key Vault for
# consumption by downstream application deployments and ConfigMap generation.
#
# Secret-name convention (azure/parameter-store):
#   ${environment_name}-${client_id}-temporal-<key>
# The AWS ALB target_group_arn / listener_rule_arn outputs are dropped (AGIC
# manages the Application Gateway routing, no ARNs to hand over).
# =============================================================================

locals {
  temporal_ns = kubernetes_namespace.temporal.metadata[0].name

  temporal_frontend_host = "${var.temporal_release_name}-frontend-headless.${local.temporal_ns}.svc.cluster.local"

  # Always-present coordinates.
  temporal_handover_base = {
    "temporal/namespace"         = local.temporal_ns
    "temporal/host"              = local.temporal_frontend_host
    "temporal/port"              = tostring(var.temporal_frontend_port)
    "temporal/frontend_endpoint" = "${local.temporal_frontend_host}:${var.temporal_frontend_port}"
    "temporal/web_endpoint"      = "${var.temporal_release_name}-web.${local.temporal_ns}.svc.cluster.local:${var.temporal_web_port}"
  }

  # URL coordinate only when a domain is resolved (parallels the AWS count gate).
  temporal_handover_urls = local.temporal_external_url != "" ? {
    "temporal/external_url" = local.temporal_external_url
  } : {}

  temporal_handover_values = merge(
    local.temporal_handover_base,
    local.temporal_handover_urls,
  )

  # Flatten to valid Key Vault secret names ("/" and "_" -> "-").
  temporal_handover_secret_names = var.publish_handover_outputs ? {
    for path, value in local.temporal_handover_values :
    path => replace(replace("${local.kv_prefix}-${path}", "/", "-"), "_", "-")
  } : {}
}

resource "azurerm_key_vault_secret" "handover" {
  for_each = local.temporal_handover_secret_names

  key_vault_id = data.azurerm_key_vault.handover.id
  name         = each.value
  value        = local.temporal_handover_values[each.key]
  content_type = "text/plain"
  tags         = local.common_tags
}
