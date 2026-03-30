# =============================================================================
# SSM Parameter Store - Write Outputs for Downstream Services
# =============================================================================
# This file writes Audit database configuration to SSM for consumption by:
# - Application deployments that need audit database access
# - ConfigMap generation pipelines
# =============================================================================

# -----------------------------------------------------------------------------
# Audit Namespace Output
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "audit_namespace" {
  name        = "${local.ssm_prefix}/audit/namespace"
  type        = "SecureString"
  value       = kubernetes_namespace.audit.metadata[0].name
  description = "Kubernetes namespace where Audit is deployed"

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Audit Database Configuration
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "audit_database_name" {
  name        = "${local.ssm_prefix}/audit/database_name"
  type        = "SecureString"
  value       = var.audit_database_name
  description = "Audit database name"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "audit_database_host" {
  name        = "${local.ssm_prefix}/audit/database_host"
  type        = "SecureString"
  value       = local.aurora_endpoint
  description = "Audit database host (Aurora endpoint)"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "audit_database_port" {
  name        = "${local.ssm_prefix}/audit/database_port"
  type        = "SecureString"
  value       = tostring(var.postgresql_port)
  description = "Audit database port"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "audit_database_user" {
  name        = "${local.ssm_prefix}/audit/database_user"
  type        = "SecureString"
  value       = var.audit_db_user
  description = "Audit database username"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "audit_database_password" {
  name        = "${local.ssm_prefix}/audit/database_password"
  type        = "SecureString"
  value       = local.audit_db_password
  description = "Audit database password"

  tags = local.common_tags
}
