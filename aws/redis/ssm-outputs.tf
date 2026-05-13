# =============================================================================
# SSM Parameter Store Outputs
# =============================================================================
# Write Redis configuration to SSM Parameter Store for use by other modules.
# =============================================================================

# Redis Host
resource "aws_ssm_parameter" "redis_host" {
  count = var.store_credentials_in_ssm ? 1 : 0

  name        = "${local.ssm_prefix}/redis/host"
  description = "Redis master host endpoint"
  type        = "String"
  value       = local.redis_host
  overwrite   = true

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# Redis Headless Host (for StatefulSet access)
resource "aws_ssm_parameter" "redis_headless_host" {
  count = var.store_credentials_in_ssm ? 1 : 0

  name        = "${local.ssm_prefix}/redis/headless_host"
  description = "Redis headless service endpoint (for StatefulSet discovery)"
  type        = "String"
  value       = local.redis_headless_host
  overwrite   = true

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# Redis Port
resource "aws_ssm_parameter" "redis_port" {
  count = var.store_credentials_in_ssm ? 1 : 0

  name        = "${local.ssm_prefix}/redis/port"
  description = "Redis port"
  type        = "String"
  value       = tostring(local.redis_port)
  overwrite   = true

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# Redis Password (SecureString)
resource "aws_ssm_parameter" "redis_password" {
  count = var.store_credentials_in_ssm ? 1 : 0

  name        = "${local.ssm_prefix}/redis/password"
  description = "Redis authentication password"
  type        = "SecureString"
  value       = local.redis_password
  overwrite   = true

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# Redis Connection URL
resource "aws_ssm_parameter" "redis_url" {
  count = var.store_credentials_in_ssm ? 1 : 0

  name        = "${local.ssm_prefix}/redis/url"
  description = "Redis connection URL"
  type        = "SecureString"
  value       = "redis://:${local.redis_password}@${local.redis_host}:${local.redis_port}"
  overwrite   = true

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# Redis Namespace
resource "aws_ssm_parameter" "redis_namespace" {
  count = var.store_credentials_in_ssm ? 1 : 0

  name        = "${local.ssm_prefix}/redis/namespace"
  description = "Kubernetes namespace where Redis is deployed"
  type        = "String"
  value       = var.redis_namespace
  overwrite   = true

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}