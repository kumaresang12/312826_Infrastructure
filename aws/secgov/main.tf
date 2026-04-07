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

# Keycloak provider — connects to the existing Keycloak instance in the cluster.
# initial_login = false so the provider does not fail when enable_tenant_setup = false
# (keycloak_external_url is empty string in that case and no resources are created).
provider "keycloak" {
  client_id     = "admin-cli"
  username      = var.keycloak_admin_user
  password      = var.keycloak_admin_password
  url           = local.keycloak_external_url
  initial_login = false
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

  tags = local.common_tags
}

# =============================================================================
# Sub-Module: Keycloak Tenant Setup
# Creates the tenant_a realm, 4 OIDC clients, 6 test users, client roles,
# user-role assignments, and OBO scope mappings on the existing Keycloak
# instance. Enabled for sandbox (devops17) and development (dev01).
# =============================================================================

module "keycloak_tenant" {
  count  = var.enable_tenant_setup ? 1 : 0
  source = "./modules/keycloak-tenant"

  realm_name = var.tenant_realm_name
  region     = var.tenant_region != "" ? var.tenant_region : var.aws_region

  marketplace_backend_core_client_id = var.tenant_marketplace_backend_core_client_id
  marketplace_web_core_client_id     = var.tenant_marketplace_web_core_client_id
  canvas_backend_core_client_id      = var.tenant_canvas_backend_core_client_id
  canvas_web_core_client_id          = var.tenant_canvas_web_core_client_id

  users_password = var.tenant_users_password

  keycloak_url            = local.keycloak_external_url
  keycloak_admin_user     = var.keycloak_admin_user
  keycloak_admin_password = var.keycloak_admin_password
}


