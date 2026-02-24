# =============================================================================
# Control Tower Submodule - Main Configuration
# =============================================================================
# This submodule creates resources for the Control Tower application.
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

  # Control Tower external URL
  control_tower_external_url = var.environment_base_url != "" ? "${var.environment_base_url}${var.control_tower_path}" : ""

  # Module-specific tags
  module_tags = merge(var.tags, {
    Application = "control-tower"
  })
}

# =============================================================================
# Resources
# =============================================================================

# TODO: Add Keycloak client and other resources for Control Tower
# Example:
# resource "keycloak_openid_client" "control_tower" {
#   realm_id  = var.keycloak_realm_name
#   client_id = var.keycloak_client_id
#   ...
# }
