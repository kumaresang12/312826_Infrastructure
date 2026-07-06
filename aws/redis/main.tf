# =============================================================================
# Redis Deployment
# =============================================================================
# This module deploys Redis to AWS EKS using Kubernetes manifests.
#
# Redis is an in-memory data structure store, used as a database, cache,
# message broker, and queue.
#
# Version: 7-alpine (lightweight Alpine-based image)
#
# Prerequisites:
#   - EKS cluster deployed (Foundation pipeline)
#   - SSM parameters populated by Foundation
#
# Usage:
#   tofu init
#   tofu plan -var-file="tfvars/devops03.tfvars"
#   tofu apply -var-file="tfvars/devops03.tfvars"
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
    random = {
      source  = "hashicorp/random"
      version = ">= 3.0"
    }
  }
}

provider "aws" {
  region = var.aws_region

  ignore_tags {
    keys = ["EnvironmentType"]
  }
}

# Configure Kubernetes provider to connect to EKS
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

# Get current AWS account ID for IAM resources
data "aws_caller_identity" "current" {}
