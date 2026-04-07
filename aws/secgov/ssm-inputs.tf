# =============================================================================
# SSM Parameter Store - Read Dependencies from Previous Pipelines
# =============================================================================

# -----------------------------------------------------------------------------
# EKS Cluster Configuration (from Foundation pipeline)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "eks_cluster_name" {
  name = "${local.ssm_prefix}/eks/cluster_name"
}

data "aws_ssm_parameter" "eks_oidc_provider_arn" {
  name = "${local.ssm_prefix}/eks/oidc_provider_arn"
}

data "aws_ssm_parameter" "eks_oidc_provider_url" {
  name = "${local.ssm_prefix}/eks/oidc_provider_url"
}

# -----------------------------------------------------------------------------
# Keycloak External URL (from Keycloak pipeline)
# Required when enable_tenant_setup = true so the keycloak provider can
# connect to the existing Keycloak instance in the cluster.
# Written by ot_keycloak_aws_deployment after deployment.
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "keycloak_external_url" {
  count = var.enable_tenant_setup ? 1 : 0
  name  = "${local.ssm_prefix}/keycloak/external_url"
}
