# =============================================================================
# Network Module - Provider Requirements (Azure)
# =============================================================================
# Azure equivalent of aws/network (which is CloudFormation: riai-vpc.yaml).
# Reimplemented as a STANDALONE OpenTofu root module: it has its own state and
# is intended to be run ONCE per environment, separately from the orchestrated
# component deployment.
# =============================================================================

terraform {
  required_version = ">= 1.0.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.0.0"
    }
  }
}

# =============================================================================
# Provider Configuration
# =============================================================================
# The azurerm provider REQUIRES a features block. Subscription and
# authentication come from the environment (az login / OIDC / env vars);
# var.subscription_id only scopes where resources are created.

provider "azurerm" {
  features {
    resource_group {
      prevent_deletion_if_contains_resources = true
    }
  }

  subscription_id     = var.subscription_id != "" ? var.subscription_id : null
  storage_use_azuread = true
}
