# =============================================================================
# IAM Bootstrap Module - Provider Requirements (Azure)
# =============================================================================

terraform {
  required_version = ">= 1.0.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.0.0"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = ">= 3.0.0"
    }
  }
}

# =============================================================================
# Provider Configuration
# =============================================================================
# The azurerm provider REQUIRES a features block (unlike the AWS provider,
# which can run with an implicit default configuration). Subscription and
# authentication are taken from the environment (az login / OIDC / env vars);
# var.subscription_id only scopes the role assignments, not the provider.

provider "azurerm" {
  features {}

  # Honour an explicitly provided subscription_id; otherwise fall back to the
  # one resolved from the current az login / OIDC context.
  subscription_id = var.subscription_id != "" ? var.subscription_id : null
}

provider "azuread" {}
