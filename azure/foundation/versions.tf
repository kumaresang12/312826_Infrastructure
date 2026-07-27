# =============================================================================
# Foundation Module - Provider Requirements (Azure)
# =============================================================================
# Azure equivalent of aws/foundation (EKS + node groups + IRSA/OIDC + EFS +
# ALB + S3 ALB logs + Helm add-ons). Reimplemented as a STANDALONE OpenTofu
# root module with its own state (run once per environment), consistent with
# azure/network.
#
# Step 5 scope (confirmed with user):
#   - AKS (Azure CNI dynamic pods, OIDC issuer + Workload Identity)
#   - Native AKS add-ons as toggles (AGIC, Container Insights/OMS,
#     Key Vault Secrets Provider CSI, Azure Policy)
#   - Application Gateway (BYO) wired to the AGIC add-on
#   - Azure Files (Storage Account + File Share; the Azure File CSI driver is
#     built into AKS)
#   - Workload Identity (OIDC issuer) + optional sample federated identity
#
# No helm/kubernetes providers are required: every add-on is a NATIVE AKS
# managed add-on configured directly on azurerm_kubernetes_cluster.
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
    key_vault {
      purge_soft_delete_on_destroy    = false
      recover_soft_deleted_key_vaults = true
    }
  }

  subscription_id     = var.subscription_id != "" ? var.subscription_id : null
  storage_use_azuread = true
}
