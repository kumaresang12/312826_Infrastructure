# =============================================================================
# Temporal Module - Provider Requirements (Azure)
# =============================================================================
# Azure equivalent of aws/temporal/main.tf provider block. Like azure/keycloak
# this is a DATA-PLANE module: it deploys Temporal onto the AKS cluster
# (kubernetes + helm + kubectl providers) and creates the Temporal OIDC client
# in Keycloak (keycloak provider), mirroring the AWS module.
#
# AWS → Azure provider mapping:
#   aws        (EKS data sources + token)  -> azurerm (Key Vault reads + AKS data source)
#   kubernetes (EKS exec/token)            -> kubernetes (AKS kube_admin_config)
#   helm       (EKS exec/token)            -> helm       (AKS kube_admin_config)
#   kubectl    (EKS exec/token)            -> kubectl    (AKS kube_admin_config)
#   keycloak                               -> keycloak   (unchanged)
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
    helm = {
      source  = "hashicorp/helm"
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
  }
}
