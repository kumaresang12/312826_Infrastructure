# =============================================================================
# Outputs
# =============================================================================

output "redis_namespace" {
  description = "Kubernetes namespace where Redis is deployed"
  value       = kubernetes_namespace.redis.metadata[0].name
}

output "redis_release_name" {
  description = "Helm release name for Redis"
  value       = helm_release.redis.name
}

output "redis_host" {
  description = "Redis master host endpoint"
  value       = local.redis_host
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

output "redis_architecture" {
  description = "Redis deployment architecture"
  value       = var.redis_architecture
}

output "redis_image_tag" {
  description = "Redis Docker image tag"
  value       = var.redis_image_tag
}

output "redis_ssm_parameters" {
  description = "SSM parameter paths for Redis configuration"
  value = var.store_credentials_in_ssm ? {
    host     = aws_ssm_parameter.redis_host[0].name
    port     = aws_ssm_parameter.redis_port[0].name
    password = aws_ssm_parameter.redis_password[0].name
    url      = aws_ssm_parameter.redis_url[0].name
  } : {}
}
