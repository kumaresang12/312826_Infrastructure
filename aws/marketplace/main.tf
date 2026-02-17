# =============================================================================
# Marketplace Module - Provider Configuration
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
