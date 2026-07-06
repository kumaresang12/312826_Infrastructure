# =============================================================================
# RAI Specific Configuration - Temporal Backend (Azure)
# =============================================================================
# This file configures the OpenTofu/Terraform backend for state storage.
# The backend is configured dynamically via CLI arguments in the pipeline.
# =============================================================================

terraform {
  # Backend configured dynamically via CLI:
  # -backend-config="resource_group_name=<state-rg>"
  # -backend-config="storage_account_name=<state-sa>"
  # -backend-config="container_name=<state-container>"
  # -backend-config="key=temporal_<environment>.tfstate"
  backend "azurerm" {}
}
