# =============================================================================
# SSM Parameter Store — Read Dependencies from Upstream Pipelines
# =============================================================================

# ----------------------------------------------------------------------------
# EKS Cluster (from foundation / EKS pipeline)
# ----------------------------------------------------------------------------
data "aws_ssm_parameter" "eks_cluster_name" {
  name = "${local.ssm_prefix}/eks/cluster_name"
}

data "aws_ssm_parameter" "eks_oidc_provider_arn" {
  name = "${local.ssm_prefix}/eks/oidc_provider_arn"
}

data "aws_ssm_parameter" "eks_oidc_provider_url" {
  name = "${local.ssm_prefix}/eks/oidc_provider_url"
}

# ----------------------------------------------------------------------------
# Kafka (from kafka pipeline) — used in ADOT scrape config + alarm dimensions
# ----------------------------------------------------------------------------
data "aws_ssm_parameter" "kafka_cluster_name" {
  name = "${local.ssm_prefix}/kafka/cluster_name"
}
