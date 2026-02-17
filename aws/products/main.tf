# =============================================================================
# Products Module - Provider Configuration
# =============================================================================
# This module manages application products (marketplace, etc.) deployed to the
# RIAI platform. Each product is a submodule that can be enabled/disabled via
# feature flags.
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

provider "aws" {
  region = var.aws_region
}

# Configure Keycloak provider for client management
# Uses the admin credentials from SSM (stored by Keycloak pipeline)
provider "keycloak" {
  client_id = "admin-cli"
  username  = local.keycloak_admin_user
  password  = local.keycloak_admin_password
  url       = local.keycloak_external_url
}

# Get current AWS account ID and region
data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

# =============================================================================
# Product Submodules - Conditionally enabled via feature flags
# =============================================================================

module "marketplace" {
  source = "./modules/marketplace"
  count  = var.enable_marketplace ? 1 : 0

  # Common configuration
  environment_name = var.environment_name
  environment_type = var.environment_type
  aws_region       = var.aws_region

  # Keycloak configuration (passed from parent)
  keycloak_realm_name   = local.keycloak_realm_name
  keycloak_external_url = local.keycloak_external_url

  # URL configuration
  domain_name            = var.domain_name
  marketplace_path       = var.marketplace_path
  environment_base_url   = local.environment_base_url

  # Keycloak client configuration
  keycloak_client_id = var.marketplace_keycloak_client_id

  # Tags
  tags = local.common_tags
}

# =============================================================================
# Future Product Modules (examples)
# =============================================================================

# module "analytics" {
#   source = "./modules/analytics"
#   count  = var.enable_analytics ? 1 : 0
#   ...
# }

# module "reporting" {
#   source = "./modules/reporting"
#   count  = var.enable_reporting ? 1 : 0
#   ...
# }
