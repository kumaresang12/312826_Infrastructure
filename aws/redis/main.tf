# =============================================================================
# Redis Deployment
# =============================================================================
# This module deploys BOTH:
#   - Self-hosted Redis on EKS (Kubernetes StatefulSet) — existing workload
#   - AWS managed ElastiCache Serverless (Valkey 8) — new replacement
#
# Both run in parallel during migration. The self-hosted Redis will be
# decommissioned once all consumers have migrated to the managed endpoint.
#
# Prerequisites:
#   - EKS cluster deployed (Foundation pipeline)
#   - VPC/subnets deployed (Network pipeline)
#   - SSM parameters populated by upstream pipelines
#
# Usage:
#   tofu init
#   tofu plan -var-file="tfvars/base.tfvars" -var-file="tfvars/sandbox.tfvars" \
#     -var="environment_name=devops03" -var="aws_region=us-east-1"
#   tofu apply -var-file="tfvars/base.tfvars" -var-file="tfvars/sandbox.tfvars" \
#     -var="environment_name=devops03" -var="aws_region=us-east-1"
# =============================================================================

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"  # Minimum 5.34.0 required for aws_elasticache_serverless_cache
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
