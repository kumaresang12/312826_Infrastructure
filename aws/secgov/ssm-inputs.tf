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
# Keycloak Realm Configuration (from Keycloak pipeline)
# Required when enable_keycloak_config = true (sandbox / development envs)
# Written by the ot_keycloak_aws_deployment pipeline after realm creation.
# For tenant_a testing (e.g., devops17, dev01) the Keycloak pipeline must be
# run with keycloak_realm_name = "tenant_a" before applying secgov.
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "keycloak_realm_name" {
  count = var.enable_keycloak_config ? 1 : 0
  name  = "${local.ssm_prefix}/keycloak/realm_name"
}

data "aws_ssm_parameter" "keycloak_external_url" {
  count = var.enable_keycloak_config ? 1 : 0
  name  = "${local.ssm_prefix}/keycloak/external_url"
}

data "aws_ssm_parameter" "keycloak_issuer_url" {
  count = var.enable_keycloak_config ? 1 : 0
  name  = "${local.ssm_prefix}/keycloak/oidc/issuer_url"
}
