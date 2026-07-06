# =============================================================================
# Keycloak Module - Provider Requirements (Azure)
# =============================================================================
# Azure equivalent of aws/keycloak/main.tf provider block. Unlike the upstream
# Azure modules (network/foundation/aurora) this is a DATA-PLANE module: it
# deploys Keycloak onto the AKS cluster (kubernetes + kubectl providers) and
# configures the realm via the keycloak provider, mirroring the AWS module.
#
# AWS → Azure provider mapping:
#   aws        (EKS data sources + token)  -> azurerm (Key Vault reads + AKS data source)
#   kubernetes (EKS exec/token)            -> kubernetes (AKS kube_admin_config)
#   kubectl    (EKS exec/token)            -> kubectl    (AKS kube_admin_config)
#   keycloak                               -> keycloak   (unchanged)
#   null                                   -> null       (readiness wait)
# =============================================================================

terraform {
  required_version = ">= 1.0.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.0.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.0"
    }
    kubectl = {
      source  = "gavinbunney/kubectl"
      version = "~> 1.14"
    }
    keycloak = {
      source  = "keycloak/keycloak"
      version = "~> 5.0"
    }
    null = {
      source  = "hashicorp/null"
      version = "~> 3.0"
    }
  }
}
