# =============================================================================
# Keycloak Module - Handover Outputs to Key Vault (Azure)
# =============================================================================
# Replaces the AWS keycloak ssm-outputs.tf (/${env}/riai/keycloak/*). Keycloak
# is an upstream dependency for downstream services (temporal, opa, products,
# ...) that authenticate against the realm: it publishes the service endpoint,
# external/realm URLs and realm metadata to the shared Key Vault.
#
# Secret-name convention (azure/parameter-store):
#   ${environment_name}-${client_id}-keycloak-<key>
# The AWS ALB target_group_arn / listener_rule_arn outputs are dropped (AGIC
# manages the Application Gateway routing, no ARNs to hand over).
# =============================================================================

locals {
  keycloak_svc_host = "keycloak.${kubernetes_namespace.keycloak.metadata[0].name}.svc.cluster.local"

  # Always-present coordinates.
  keycloak_handover_base = {
    "keycloak/namespace"          = kubernetes_namespace.keycloak.metadata[0].name
    "keycloak/host"               = local.keycloak_svc_host
    "keycloak/port"               = tostring(var.keycloak_service_port)
    "keycloak/endpoint"           = "${local.keycloak_svc_host}:${var.keycloak_service_port}"
    "keycloak/realm_name"         = local.keycloak_realm_name
    "keycloak/realm_display_name" = local.keycloak_realm_display_name
    "keycloak/oidc_provider"      = local.oidc_provider_name
    "keycloak/pkce_enabled"       = local.pkce_enabled ? "true" : "false"
  }

  # URL coordinates only when a domain is resolved (parallels the AWS count gate).
  keycloak_handover_urls = local.keycloak_external_url != "" ? {
    "keycloak/external_url" = local.keycloak_external_url
    "keycloak/realm_url"    = local.keycloak_realm_url
  } : {}

  # OIDC endpoint coordinates (only when the issuer URL resolves).
  keycloak_handover_oidc = local.keycloak_issuer_url != "" ? {
    "keycloak/oidc/issuer_url" = local.keycloak_issuer_url
    "keycloak/oidc/auth_url"   = local.keycloak_auth_url
    "keycloak/oidc/token_url"  = local.keycloak_token_url
    "keycloak/oidc/jwks_url"   = local.keycloak_jwks_url
    "keycloak/oidc/logout_url" = local.keycloak_logout_url
  } : {}

  keycloak_handover_values = merge(
    local.keycloak_handover_base,
    local.keycloak_handover_urls,
    local.keycloak_handover_oidc,
  )

  # Flatten to valid Key Vault secret names ("/" and "_" -> "-").
  keycloak_handover_secret_names = var.publish_handover_outputs ? {
    for path, value in local.keycloak_handover_values :
    path => replace(replace("${local.kv_prefix}-${path}", "/", "-"), "_", "-")
  } : {}
}

resource "azurerm_key_vault_secret" "handover" {
  for_each = local.keycloak_handover_secret_names

  key_vault_id = data.azurerm_key_vault.handover.id
  name         = each.value
  value        = local.keycloak_handover_values[each.key]
  content_type = "text/plain"
  tags         = local.common_tags
}

# Admin username as a dedicated secret (parallels the SecureString
# /${env}/riai/keycloak/admin_user). Supports rotation: the lifecycle block
# prevents Terraform from reverting a manually rotated value.
resource "azurerm_key_vault_secret" "admin_user" {
  count = var.publish_handover_outputs ? 1 : 0

  key_vault_id = data.azurerm_key_vault.handover.id
  name         = "${local.kv_prefix}-keycloak-administrator-user"
  value        = var.keycloak_admin_user
  content_type = "text/plain"
  tags         = local.common_tags

  lifecycle {
    ignore_changes = [value]
  }
}
