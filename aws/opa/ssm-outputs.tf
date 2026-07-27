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

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "opa_external_url" {
  count = local.opa_external_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/opa/external_url"
  type        = "String"
  value       = local.opa_external_url
  description = "OPA external URL for API access"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "opa_endpoint" {
  name        = "${local.ssm_prefix}/opa/endpoint"
  type        = "String"
  value       = "http://opa.${kubernetes_namespace.opa.metadata[0].name}.svc.cluster.local:8181"
  description = "OPA internal service endpoint"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

# -----------------------------------------------------------------------------
# OPA Bearer Token - Credentials
# -----------------------------------------------------------------------------
resource "random_password" "opa_bearer_token" {
  count   = var.opa_bearer_token == "" ? 1 : 0
  length  = 64
  special = false
}

locals {
  opa_bearer_token_value = var.opa_bearer_token != "" ? var.opa_bearer_token : random_password.opa_bearer_token[0].result
}

resource "aws_kms_key" "opa_ssm" {
  description             = "KMS CMK for OPA SSM SecureString parameters"
  deletion_window_in_days = 7
  enable_key_rotation     = true

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowRootAccountFullControl"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid    = "AllowSSMEncryptDecrypt"
        Effect = "Allow"
        Principal = {
          Service = "ssm.amazonaws.com"
        }
        Action = [
          "kms:GenerateDataKey",
          "kms:Decrypt"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:SourceAccount" = data.aws_caller_identity.current.account_id
          }
        }
      }
    ]
  })

  tags = local.common_tags
}

resource "aws_kms_alias" "opa_ssm" {
  name          = "alias/${var.environment_name}/riai/opa/ssm"
  target_key_id = aws_kms_key.opa_ssm.key_id
}

resource "aws_ssm_parameter" "opa_bearer_token" {
  name        = "${local.ssm_prefix}/opa/bearer_token"
  type        = "SecureString"
  key_id      = aws_kms_key.opa_ssm.arn
  value       = local.opa_bearer_token_value
  description = "OPA bearer token for API authentication - loaded at deploy time"
  overwrite   = true

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "kubernetes_secret" "opa_credentials" {
  metadata {
    name      = "opa-credentials"
    namespace = kubernetes_namespace.opa.metadata[0].name
  }

  data = {
    bearer_token = local.opa_bearer_token_value
  }

  type = "Opaque"

  depends_on = [kubernetes_namespace.opa]
}

