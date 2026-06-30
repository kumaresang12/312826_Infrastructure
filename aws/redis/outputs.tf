# =============================================================================
# Outputs
# =============================================================================

# =============================================================================
# Self-hosted Redis Outputs
# =============================================================================

output "redis_namespace" {
  description = "Kubernetes namespace where self-hosted Redis is deployed"
  value       = var.redis_namespace
}

output "redis_host" {
  description = "Self-hosted Redis host endpoint"
  value       = local.selfhosted_redis_host
}

output "redis_headless_host" {
  description = "Self-hosted Redis headless service endpoint (for StatefulSet discovery)"
  value       = local.selfhosted_redis_headless_host
}

output "redis_port" {
  description = "Self-hosted Redis port"
  value       = local.selfhosted_redis_port
}

output "redis_password" {
  description = "Self-hosted Redis authentication password"
  value       = local.selfhosted_redis_password
  sensitive   = true
}

output "redis_connection_url" {
  description = "Self-hosted Redis connection URL (includes password)"
  value       = "redis://:${local.selfhosted_redis_password}@${local.selfhosted_redis_host}:${local.selfhosted_redis_port}"
  sensitive   = true
}

output "redis_image_tag" {
  description = "Redis Docker image tag"
  value       = var.redis_image_tag
}

output "redis_config" {
  description = "Self-hosted Redis configuration settings"
  value = {
    maxmemory        = var.redis_maxmemory
    maxmemory_policy = var.redis_maxmemory_policy
    appendonly       = var.redis_appendonly
    appendfsync      = var.redis_appendfsync
    tcp_keepalive    = var.redis_tcp_keepalive
    loglevel         = var.redis_loglevel
  }
}

output "redis_security" {
  description = "Self-hosted Redis security settings"
  value = {
    network_policy_enabled = var.redis_network_policy_enabled
    readonly_rootfs        = var.redis_readonly_rootfs
    run_as_non_root        = true
  }
}

output "redis_ssm_parameters" {
  description = "SSM parameter paths for self-hosted Redis"
  value = var.store_credentials_in_ssm ? {
    host          = aws_ssm_parameter.redis_host[0].name
    headless_host = aws_ssm_parameter.redis_headless_host[0].name
    port          = aws_ssm_parameter.redis_port[0].name
    password      = aws_ssm_parameter.redis_password[0].name
    url           = aws_ssm_parameter.redis_url[0].name
    namespace     = aws_ssm_parameter.redis_namespace[0].name
  } : {}
}

# =============================================================================
# Managed Redis (ElastiCache Serverless) Outputs
# =============================================================================

output "managed_redis_host" {
  description = "ElastiCache Serverless endpoint address"
  value       = local.managed_redis_host
}

output "managed_redis_port" {
  description = "ElastiCache Serverless port"
  value       = local.managed_redis_port
}

output "managed_redis_url" {
  description = "ElastiCache Serverless connection URL (TLS)"
  value       = "rediss://${local.managed_redis_host}:${local.managed_redis_port}"
}

output "managed_redis_arn" {
  description = "ARN of the ElastiCache Serverless cache"
  value       = aws_elasticache_serverless_cache.redis.arn
}

output "managed_redis_status" {
  description = "Status of the ElastiCache Serverless cache"
  value       = aws_elasticache_serverless_cache.redis.status
}

output "managed_redis_security_group_id" {
  description = "Security group ID for ElastiCache"
  value       = aws_security_group.elasticache.id
}

output "managed_redis_kms_key_arn" {
  description = "KMS key ARN used for ElastiCache encryption"
  value       = aws_kms_key.elasticache.arn
}

output "managed_redis_ssm_parameters" {
  description = "SSM parameter paths for managed ElastiCache"
  value = var.store_credentials_in_ssm ? {
    host = aws_ssm_parameter.managed_redis_host[0].name
    port = aws_ssm_parameter.managed_redis_port[0].name
    url  = aws_ssm_parameter.managed_redis_url[0].name
  } : {}
}
