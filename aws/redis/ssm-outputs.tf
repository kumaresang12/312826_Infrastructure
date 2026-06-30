# =============================================================================
# SSM Parameter Store Outputs
# =============================================================================
# Write Redis configuration to SSM Parameter Store for use by other modules.
# Both self-hosted and managed endpoints are published.
# =============================================================================

# =============================================================================
# Self-hosted Redis SSM Parameters
# =============================================================================

resource "aws_ssm_parameter" "redis_host" {
  count = var.store_credentials_in_ssm ? 1 : 0

  name        = "${local.ssm_prefix}/redis/host"
  description = "Redis self-hosted host endpoint"
  type        = "String"
  value       = local.selfhosted_redis_host
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "redis_headless_host" {
  count = var.store_credentials_in_ssm ? 1 : 0

  name        = "${local.ssm_prefix}/redis/headless_host"
  description = "Redis headless service endpoint (for StatefulSet discovery)"
  type        = "String"
  value       = local.selfhosted_redis_headless_host
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "redis_port" {
  count = var.store_credentials_in_ssm ? 1 : 0

  name        = "${local.ssm_prefix}/redis/port"
  description = "Redis self-hosted port"
  type        = "String"
  value       = tostring(local.selfhosted_redis_port)
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "redis_password" {
  count = var.store_credentials_in_ssm ? 1 : 0

  name        = "${local.ssm_prefix}/redis/password"
  description = "Redis self-hosted authentication password"
  type        = "SecureString"
  value       = local.selfhosted_redis_password
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "redis_url" {
  count = var.store_credentials_in_ssm ? 1 : 0

  name        = "${local.ssm_prefix}/redis/url"
  description = "Redis self-hosted connection URL"
  type        = "SecureString"
  value       = "redis://:${local.selfhosted_redis_password}@${local.selfhosted_redis_host}:${local.selfhosted_redis_port}"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "redis_namespace" {
  count = var.store_credentials_in_ssm ? 1 : 0

  name        = "${local.ssm_prefix}/redis/namespace"
  description = "Kubernetes namespace where Redis is deployed"
  type        = "String"
  value       = var.redis_namespace
  overwrite   = true

  tags = local.common_tags
}

# =============================================================================
# Managed Redis (ElastiCache Serverless) SSM Parameters
# =============================================================================
# Authentication model: ElastiCache Serverless does NOT use password-based auth.
# Access is secured via:
#   1. TLS encryption in transit (always enabled, use rediss:// scheme)
#   2. Security group restricting network access to VPC + VPN CIDRs
# Applications connect using the endpoint URL without credentials.
# =============================================================================

resource "aws_ssm_parameter" "managed_redis_host" {
  count = var.store_credentials_in_ssm ? 1 : 0

  name        = "${local.ssm_prefix}/redis/managed/host"
  description = "ElastiCache Serverless endpoint address"
  type        = "String"
  value       = local.managed_redis_host
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "managed_redis_port" {
  count = var.store_credentials_in_ssm ? 1 : 0

  name        = "${local.ssm_prefix}/redis/managed/port"
  description = "ElastiCache Serverless port"
  type        = "String"
  value       = tostring(local.managed_redis_port)
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "managed_redis_url" {
  count = var.store_credentials_in_ssm ? 1 : 0

  name        = "${local.ssm_prefix}/redis/managed/url"
  description = "ElastiCache Serverless connection URL (TLS, no password - auth via SG + TLS)"
  type        = "SecureString"
  value       = "rediss://${local.managed_redis_host}:${local.managed_redis_port}"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "managed_redis_auth_model" {
  count = var.store_credentials_in_ssm ? 1 : 0

  name        = "${local.ssm_prefix}/redis/managed/auth_model"
  description = "Managed Redis authentication model (no password; secured by TLS + Security Group)"
  type        = "String"
  value       = "tls-sg"
  overwrite   = true

  tags = local.common_tags
}
