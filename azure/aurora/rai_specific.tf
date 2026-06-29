# =============================================================================
# RAI Specific Configuration - Aurora Backend Configuration (Azure)
# =============================================================================
# Standalone state: the aurora (PostgreSQL Flexible Server) module is deployed
# once per environment, separately from the orchestrated component deployment.
# It keeps its own state file in the shared azurerm backend (see
# azure/remote-state-backend).
#
# The backend is configured dynamically at `tofu init` time:
#   -backend-config="resource_group_name=<rg-name>"
#   -backend-config="storage_account_name=<sa-name>"
#   -backend-config="container_name=tfstate"
#   -backend-config="key=aurora_<environment>.tfstate"
#   -backend-config="use_oidc=true"           (CI/CD via OIDC)
#   -backend-config="use_azuread_auth=true"
# =============================================================================

terraform {
  backend "azurerm" {}
}
