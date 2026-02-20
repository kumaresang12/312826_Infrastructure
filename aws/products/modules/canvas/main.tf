# =============================================================================
# Canvas Submodule - Main Configuration
# =============================================================================
# This submodule creates resources for the Canvas application.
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

  # Canvas external URL
  canvas_external_url = var.environment_base_url != "" ? "${var.environment_base_url}${var.canvas_path}" : ""

  # Module-specific tags
  #module_tags = merge(var.tags, {
  #  Application = "canvas"
  #})
}

# =============================================================================
# Resources
# =============================================================================

# TODO: Add Keycloak client and other resources for Canvas
# Example:
# resource "keycloak_openid_client" "canvas" {
#   realm_id  = var.keycloak_realm_name
#   client_id = var.keycloak_client_id
#   ...
# }
