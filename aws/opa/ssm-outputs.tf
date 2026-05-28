# =============================================================================
# SSM Parameter Store - Write Outputs for Downstream Pipelines
# =============================================================================
# This file writes OPA configuration to SSM for consumption by:
# - Application deployments
# - ConfigMap generation pipelines
# - Other dependent services
# =============================================================================

# -----------------------------------------------------------------------------
# OPA Service Outputs
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "opa_namespace" {
  name        = "${local.ssm_prefix}/opa/namespace"
  type        = "String"
  value       = kubernetes_namespace.opa.metadata[0].name
  description = "Kubernetes namespace where OPA is deployed"
  overwrite   = true
  
  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_external_url" {
  count = local.opa_external_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/opa/external_url"
  type        = "String"
  value       = local.opa_external_url
  description = "OPA external URL for API access"
  overwrite   = true
  
  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_endpoint" {
  name        = "${local.ssm_prefix}/opa/endpoint"
  type        = "String"
  value       = "http://opa.${kubernetes_namespace.opa.metadata[0].name}.svc.cluster.local:8181"
  description = "OPA internal service endpoint"
  overwrite   = true
  
  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# OPA Bearer Token - Credentials
# -----------------------------------------------------------------------------
resource "random_password" "opa_bearer_token" {
  length  = 64
  special = false
}

resource "aws_ssm_parameter" "opa_bearer_token" {
  name        = "${local.ssm_prefix}/opa/bearer_token"
  type        = "SecureString"
  value       = random_password.opa_bearer_token.result
  description = "OPA bearer token for API authentication - loaded at deploy time"
  overwrite   = true

  tags = local.common_tags
}

resource "kubernetes_secret" "opa_credentials" {
  metadata {
    name      = "opa-credentials"
    namespace = kubernetes_namespace.opa.metadata[0].name
  }

  data = {
    bearer_token = random_password.opa_bearer_token.result
  }

  type = "Opaque"

  depends_on = [kubernetes_namespace.opa]
}

