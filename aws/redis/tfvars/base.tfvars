# =============================================================================
# Redis Base Configuration
# =============================================================================
# Technical settings shared across all environment types.
# These are defaults that can be overridden by environment-specific tfvars.
# =============================================================================

# =============================================================================
# Self-hosted Redis Configuration
# =============================================================================
redis_namespace = "redis"
redis_image_tag = "8-alpine"

redis_maxmemory        = "256mb"
redis_maxmemory_policy = "allkeys-lru"
redis_appendonly       = true
redis_appendfsync      = "everysec"
redis_tcp_keepalive    = 300
redis_timeout          = 0
redis_loglevel         = "notice"

redis_readonly_rootfs        = true
redis_network_policy_enabled = true

redis_persistence_enabled       = true
redis_persistence_size          = "5Gi"
redis_persistence_storage_class = "gp3-encrypted"

store_credentials_in_ssm = true

# =============================================================================
# Managed Redis (ElastiCache Serverless Valkey 8) Configuration
# =============================================================================
elasticache_major_engine_version = "8"
elasticache_snapshot_retention   = 7
elasticache_daily_snapshot_time  = "03:00"

# VPN CIDR for security group access
vpn_cidr = "172.16.0.0/21"
