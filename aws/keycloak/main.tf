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

provider "aws" {
  region = var.aws_region

  ignore_tags {
    keys = ["EnvironmentType"]
  }
}

# Configure Kubernetes provider to connect to EKS
data "aws_eks_cluster" "cluster" {
  name = local.eks_cluster_name  # From ssm-inputs.tf
}

data "aws_eks_cluster_auth" "cluster" {
  name = local.eks_cluster_name  # From ssm-inputs.tf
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

# Configure Keycloak provider for realm management
# Uses the admin credentials to authenticate to Keycloak
provider "keycloak" {
  client_id = "admin-cli"
  username  = var.keycloak_admin_user
  password  = var.keycloak_admin_password
  url       = local.keycloak_external_url
  
  # Initial delay to allow Keycloak to start
  initial_login = false
}

# Get current AWS account ID and region for IAM resources
data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
