# =============================================================================
# OPA Module - Provider Requirements (Azure)
# =============================================================================
# Azure equivalent of aws/opa/main.tf provider block. Like the other data-plane
# modules it deploys OPA onto AKS (kubernetes + kubectl providers) and creates
# the backing Azure Storage Account (azurerm) for the policy bundle, replacing
# the AWS S3 bucket + IRSA.
#
# AWS → Azure provider mapping:
#   aws        (EKS data sources + token)  -> azurerm (Key Vault + AKS data source + Storage)
#   kubernetes (EKS exec/token)            -> kubernetes (AKS kube_admin_config)
#   kubectl    (EKS exec/token)            -> kubectl    (AKS kube_admin_config)
#   random                                 -> random     (bearer token + unique SA name)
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
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }
}
