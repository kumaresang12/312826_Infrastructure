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

data "aws_ssm_parameter" "keycloak_admin_user" {
  count           = var.enable_tenant_setup ? 1 : 0
  name            = "${local.ssm_prefix}/keycloak/admin_user"
  with_decryption = true
}
# -----------------------------------------------------------------------------
# Kafka Cluster Configuration (from Kafka pipeline)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "kafka_bootstrap_servers" {
  count = var.enable_kafka_topics ? 1 : 0
  name  = "${local.ssm_prefix}/kafka/bootstrap_servers"
}

data "aws_ssm_parameter" "kafka_security_protocol" {
  count = var.enable_kafka_topics ? 1 : 0
  name  = "${local.ssm_prefix}/kafka/security_protocol"
}

data "aws_ssm_parameter" "kafka_ssl_ca_location" {
  count = var.enable_kafka_topics ? 1 : 0
  name  = "${local.ssm_prefix}/kafka/ssl_ca_location"
}

# -----------------------------------------------------------------------------
# OPA Internal Endpoint (from OPA pipeline)
# Required so control-plane-api can reach OPA without hardcoding the URL.
# Written by ot_opa_aws_deployment via aws/opa/ssm-outputs.tf.
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "opa_endpoint" {
  name = "${local.ssm_prefix}/opa/endpoint"
}

# -----------------------------------------------------------------------------
# Aurora/PostgreSQL Configuration (from Aurora pipeline)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "aurora_endpoint" {
  count = var.enable_audit && var.use_aurora_ssm ? 1 : 0
  name  = "${local.ssm_prefix}/aurora/cluster_endpoint"
}
