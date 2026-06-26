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
  }
}


provider "aws" {
  region = var.aws_region

  ignore_tags {
    keys = ["EnvironmentType"]
  }
}

data "aws_eks_cluster" "cluster" {
  name = data.aws_ssm_parameter.eks_cluster_name.value
}

data "aws_eks_cluster_auth" "cluster" {
  name = data.aws_ssm_parameter.eks_cluster_name.value
}

provider "kubernetes" {
  host                   = data.aws_eks_cluster.cluster.endpoint
  cluster_ca_certificate = base64decode(data.aws_eks_cluster.cluster.certificate_authority[0].data)
  token                  = data.aws_eks_cluster_auth.cluster.token
}
