# =============================================================================
# SecGov Module — invokes sub-modules (products pattern)
# =============================================================================

# =============================================================================
# EKS Cluster Data Source
# =============================================================================

data "aws_eks_cluster" "cluster" {
  name = local.eks_cluster_name
}

data "aws_eks_cluster_auth" "cluster" {
  name = local.eks_cluster_name
}

# =============================================================================
# Providers
# =============================================================================

provider "aws" {
  region = var.aws_region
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

# =============================================================================
# Sub-Module: S3 + IRSA
# =============================================================================

module "s3" {
  count  = var.enable_s3 ? 1 : 0
  source = "./modules/s3"

  environment_name      = var.environment_name
  client_id             = var.client_id
  eks_oidc_provider_arn = local.eks_oidc_provider_arn
  eks_oidc_provider_url = local.eks_oidc_provider_url
  service_account_name  = var.secgov_service_account_name
  secgov_namespace      = var.secgov_namespace
  create_namespace      = var.create_namespace
  aws_region            = var.aws_region

  tags = local.common_tags
}

