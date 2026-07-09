# =============================================================================
# Aurora Module - Provider Requirements (Azure)
# =============================================================================
# Azure equivalent of aws/aurora (Aurora PostgreSQL cluster + writer instance +
# subnet group + security group + parameter group + enhanced monitoring).
# Reimplemented as a STANDALONE OpenTofu root module with its own state, run
# once per environment, consistent with azure/network and azure/foundation.
#
# Aurora (a clustered, multi-instance service) maps to Azure Database for
# PostgreSQL Flexible Server (single instance + optional zone-redundant HA
# standby + optional read replicas). VNet-integrated private access mirrors
# Aurora's private DB subnet group.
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
