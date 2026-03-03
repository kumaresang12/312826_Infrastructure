# =============================================================================
# Outputs
# =============================================================================

output "redis_namespace" {
  description = "Kubernetes namespace where Redis is deployed"
  value       = var.redis_namespace
}

output "redis_host" {
  description = "Redis host endpoint"
  value       = local.redis_host
}

output "redis_headless_host" {
  description = "Redis headless service endpoint (for StatefulSet discovery)"
  value       = local.redis_headless_host
}

output "redis_port" {
  description = "Redis port"
  value       = local.redis_port
}

output "redis_password" {
  description = "Redis authentication password"
  value       = local.redis_password
  sensitive   = true
}

output "redis_connection_url" {
  description = "Redis connection URL (includes password)"
  value       = "redis://:${local.redis_password}@${local.redis_host}:${local.redis_port}"
  sensitive   = true
}

output "redis_image_tag" {
  description = "Redis Docker image tag"
  value       = var.redis_image_tag
}

output "redis_config" {
  description = "Redis configuration settings"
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
  description = "Redis security settings"
  value = {
    network_policy_enabled = var.redis_network_policy_enabled
    readonly_rootfs        = var.redis_readonly_rootfs
    run_as_non_root        = true
  }
}

output "redis_ssm_parameters" {
  description = "SSM parameter paths for Redis configuration"
  value = var.store_credentials_in_ssm ? {
    host          = aws_ssm_parameter.redis_host[0].name
    headless_host = aws_ssm_parameter.redis_headless_host[0].name
    port          = aws_ssm_parameter.redis_port[0].name
    password      = aws_ssm_parameter.redis_password[0].name
    url           = aws_ssm_parameter.redis_url[0].name
    namespace     = aws_ssm_parameter.redis_namespace[0].name
  } : {}
}
