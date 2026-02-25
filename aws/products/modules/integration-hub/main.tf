# =============================================================================
# Integration Hub Submodule - Main Configuration
# =============================================================================
# This submodule creates resources for the Integration Hub application.
# Currently a placeholder - resources will be added as needed.
# =============================================================================

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    keycloak = {
      source  = "keycloak/keycloak"
      version = "~> 5.0"
    }
  }
}

# =============================================================================
# Local Values
# =============================================================================

locals {
  ssm_prefix = "/${var.environment_name}/riai"

  # Integration Hub external URL
  integration_hub_external_url = var.environment_base_url != "" ? "${var.environment_base_url}${var.integration_hub_path}" : ""

  # Module-specific tags
  module_tags = merge(var.tags, {
    Application = "integration-hub"
  })
}

# =============================================================================
# Resources
# =============================================================================

# TODO: Add Keycloak client and other resources for Integration Hub
# Example:
# resource "keycloak_openid_client" "integration_hub" {
#   realm_id  = var.keycloak_realm_name
#   client_id = var.keycloak_client_id
#   ...
# }
