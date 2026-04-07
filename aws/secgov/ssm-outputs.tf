# =============================================================================
# SSM Parameter Store - Write Outputs for Downstream Pipelines
# =============================================================================

# -----------------------------------------------------------------------------
# S3 + IRSA Outputs
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "s3_bucket_name" {
  count = var.enable_s3 ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/s3_bucket_name"
  type        = "String"
  value       = module.s3[0].bucket_name
  description = "S3 bucket name for Evidence API file storage"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "s3_bucket_arn" {
  count = var.enable_s3 ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/s3_bucket_arn"
  type        = "String"
  value       = module.s3[0].bucket_arn
  description = "S3 bucket ARN for Evidence API file storage"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "iam_role_arn" {
  count = var.enable_s3 ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/iam_role_arn"
  type        = "String"
  value       = module.s3[0].irsa_role_arn
  description = "IRSA role ARN for Evidence API pod S3 access"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "service_account_name" {
  count = var.enable_s3 ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/service_account_name"
  type        = "String"
  value       = module.s3[0].service_account_name
  description = "Kubernetes ServiceAccount name for Evidence API"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "namespace" {
  count = var.enable_s3 ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/namespace"
  type        = "String"
  value       = module.s3[0].namespace
  description = "Kubernetes namespace for the Evidence API"
  overwrite   = true

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Keycloak Tenant Realm Configuration Outputs
# Published when enable_tenant_setup = true so that the Evidence API
# Kubernetes deployment can consume the active tenant realm settings.
# OIDC issuer URL is derived from the Keycloak external URL + realm name.
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "keycloak_realm_name" {
  count = var.enable_tenant_setup ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/keycloak_realm_name"
  type        = "String"
  value       = module.keycloak_tenant[0].realm_name
  description = "Active Keycloak realm name for Evidence API JWT validation (tenant_a)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_url" {
  count = var.enable_tenant_setup ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/keycloak_url"
  type        = "String"
  value       = local.keycloak_external_url
  description = "Keycloak external URL for Evidence API authentication"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_issuer_url" {
  count = var.enable_tenant_setup ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/keycloak_issuer_url"
  type        = "String"
  value       = "${local.keycloak_external_url}/realms/${module.keycloak_tenant[0].realm_name}"
  description = "Keycloak OIDC issuer URL for Evidence API token validation"
  overwrite   = true

  tags = local.common_tags
}
