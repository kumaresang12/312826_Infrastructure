# =============================================================================
# Enterprise Memory Submodule - Main Configuration
# =============================================================================
# This submodule creates resources for the Enterprise Memory application.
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

  # Enterprise Memory external URL
  enterprise_memory_external_url = var.environment_base_url != "" ? "${var.environment_base_url}${var.enterprise_memory_path}" : ""

  # Module-specific tags
  module_tags = merge(var.tags, {
    Application = "enterprise-memory"
  })
}

# =============================================================================
# Resources
# =============================================================================

# TODO: Add Keycloak client and other resources for Enterprise Memory
# Example:
# resource "keycloak_openid_client" "enterprise_memory" {
#   realm_id  = var.keycloak_realm_name
#   client_id = var.keycloak_client_id
#   ...
# }
