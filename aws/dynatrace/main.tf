# =============================================================================
# Dynatrace Operator Deployment
# =============================================================================
# This module deploys the Dynatrace Operator and DynKube CR to AWS EKS,
# enabling full-stack observability (OneAgent + ActiveGate + log monitoring).
#
# Prerequisites:
#   - EKS cluster deployed (Foundation pipeline)
#   - Dynatrace tenant URL and API/data-ingest tokens
#   - Tokens passed as sensitive variables from GitHub secrets
#
# Usage:
#   tofu init -backend-config="environments/<env>.tfbackend"
#   tofu plan -var-file="tfvars/base.tfvars" -var-file="tfvars/<env_type>.tfvars"
#   tofu apply -var-file="tfvars/base.tfvars" -var-file="tfvars/<env_type>.tfvars"
# =============================================================================

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.0"
    }
    kubectl = {
      source  = "gavinbunney/kubectl"
      version = "~> 1.14"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

data "aws_eks_cluster" "cluster" {
  name = local.eks_cluster_name
}

data "aws_eks_cluster_auth" "cluster" {
  name = local.eks_cluster_name
}

provider "kubernetes" {
  host                   = data.aws_eks_cluster.cluster.endpoint
  cluster_ca_certificate = base64decode(data.aws_eks_cluster.cluster.certificate_authority[0].data)
  token                  = data.aws_eks_cluster_auth.cluster.token
}

provider "kubectl" {
  host                   = data.aws_eks_cluster.cluster.endpoint
  cluster_ca_certificate = base64decode(data.aws_eks_cluster.cluster.certificate_authority[0].data)
  token                  = data.aws_eks_cluster_auth.cluster.token
  load_config_file       = false
}

provider "helm" {
  kubernetes {
    host                   = data.aws_eks_cluster.cluster.endpoint
    cluster_ca_certificate = base64decode(data.aws_eks_cluster.cluster.certificate_authority[0].data)
    token                  = data.aws_eks_cluster_auth.cluster.token
  }
}
