# =============================================================================
# SSM Parameter Store Outputs
# =============================================================================
# Write Redis configuration to SSM Parameter Store for use by other modules.
# =============================================================================

# Redis Host
resource "aws_ssm_parameter" "redis_host" {
  count = var.store_credentials_in_ssm ? 1 : 0

  name        = "/${var.environment_name}/riai/redis/host"
  description = "Redis master host endpoint"
  type        = "String"
  value       = local.redis_host
  overwrite   = true

  tags = local.common_tags
}

# Redis Port
resource "aws_ssm_parameter" "redis_port" {
  count = var.store_credentials_in_ssm ? 1 : 0

  name        = "/${var.environment_name}/riai/redis/port"
  description = "Redis port"
  type        = "String"
  value       = tostring(local.redis_port)
  overwrite   = true

  tags = local.common_tags
}

# Redis Password (SecureString)
resource "aws_ssm_parameter" "redis_password" {
  count = var.store_credentials_in_ssm ? 1 : 0

  name        = "/${var.environment_name}/riai/redis/password"
  description = "Redis authentication password"
  type        = "SecureString"
  value       = local.redis_password
  overwrite   = true

  tags = local.common_tags
}

# Redis Connection URL
resource "aws_ssm_parameter" "redis_url" {
  count = var.store_credentials_in_ssm ? 1 : 0

  name        = "/${var.environment_name}/riai/redis/url"
  description = "Redis connection URL"
  type        = "SecureString"
  value       = "redis://:${local.redis_password}@${local.redis_host}:${local.redis_port}"
  overwrite   = true

  tags = local.common_tags
}
