# =============================================================================
# RAI Specific Configuration - IAM Bootstrap Backend Configuration (Azure)
# =============================================================================
# This file configures the OpenTofu/Terraform backend for state storage.
# The backend is configured dynamically via CLI arguments in the pipeline.
# =============================================================================

terraform {
  # Backend configured dynamically via CLI:
  # -backend-config="resource_group_name=<rg-name>"
  # -backend-config="storage_account_name=<sa-name>"
  # -backend-config="container_name=tfstate"
  # -backend-config="key=oidc.tfstate"
  # -backend-config="use_oidc=true"           (CI/CD via OIDC)
  # -backend-config="use_azuread_auth=true"
  backend "azurerm" {}
}
