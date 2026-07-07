# =============================================================================
# Milvus Module - Provider Requirements (Azure)
# =============================================================================
# Azure equivalent of aws/milvus/main.tf provider block. Like azure/keycloak and
# azure/temporal this is a DATA-PLANE module: it deploys Milvus onto the AKS
# cluster (kubernetes + helm + kubectl providers) and creates the backing Azure
# Storage Account (azurerm), replacing the AWS S3 bucket + IRSA.
#
# AWS → Azure provider mapping:
#   aws        (EKS data sources + token)  -> azurerm (Key Vault reads + AKS data source + Storage)
#   kubernetes (EKS exec/token)            -> kubernetes (AKS kube_admin_config)
#   helm       (EKS exec/token)            -> helm       (AKS kube_admin_config)
#   kubectl    (EKS exec/token)            -> kubectl    (AKS kube_admin_config)
#   random                                 -> random     (unique storage account name)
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
    random = {
      source  = "hashicorp/random"
      version = ">= 3.0"
    }
  }
}
