# =============================================================================
# Local Variables
# =============================================================================

locals {
  # SSM Parameter Store prefix
  ssm_prefix = "/${var.environment_name}/riai"

  # EKS cluster name from variable or SSM
  eks_cluster_name = var.eks_cluster_name != "" ? var.eks_cluster_name : data.aws_ssm_parameter.eks_cluster_name[0].value

  # =============================================================================
  # Naming Convention
  # =============================================================================
  elasticache_name = "${var.environment_name}-riai-redis"

  # =============================================================================
  # Common tags for all resources
  # =============================================================================
  common_tags = merge(var.tags, {
    EnvironmentName = var.environment_name
    ClientId        = var.client_id
    Product         = var.product
    Owner           = var.owner
    ManagedBy       = var.managed_by
    Application     = "redis"
  })

  # =============================================================================
  # Network Configuration (from SSM - for ElastiCache)
  # =============================================================================
  resolved_vpc_id         = data.aws_ssm_parameter.vpc_id.value
  resolved_vpc_cidr       = data.aws_ssm_parameter.vpc_cidr.value
  resolved_sql_subnet_ids = split(",", data.aws_ssm_parameter.sql_subnet_ids.value)

  # =============================================================================
  # Self-hosted Redis Connection Info
  # =============================================================================
  selfhosted_redis_host          = "redis.${var.redis_namespace}.svc.cluster.local"
  selfhosted_redis_headless_host = "redis-headless.${var.redis_namespace}.svc.cluster.local"
  selfhosted_redis_port          = 6379
  selfhosted_redis_password      = var.redis_password != "" ? var.redis_password : random_password.redis_password.result

  # =============================================================================
  # Managed Redis (ElastiCache Serverless) Connection Info
  # =============================================================================
  managed_redis_host = aws_elasticache_serverless_cache.redis.endpoint[0].address
  managed_redis_port = aws_elasticache_serverless_cache.redis.endpoint[0].port

  # =============================================================================
  # Self-hosted Redis configuration
  # =============================================================================
  redis_config = {
    maxmemory        = var.redis_maxmemory
    maxmemory_policy = var.redis_maxmemory_policy
    appendonly       = var.redis_appendonly ? "yes" : "no"
    appendfsync      = var.redis_appendfsync
    protected_mode   = "yes"
    tcp_keepalive    = var.redis_tcp_keepalive
    timeout          = var.redis_timeout
    loglevel         = var.redis_loglevel
  }
}
