# =============================================================================
# Redis Base Configuration
# =============================================================================
# Technical settings shared across all environment types.
# These are defaults that can be overridden by environment-specific tfvars.
# Based on project manifests from devops/kubernetes/infrastructure/redis/
# =============================================================================

# Redis Configuration
redis_namespace    = "redis"
redis_release_name = "redis"
# redis_image_tag removed - Helm chart selects compatible image automatically

# Architecture
redis_architecture = "standalone"

# =============================================================================
# Redis Configuration (from project configmap.yaml)
# =============================================================================
redis_maxmemory        = "256mb"
redis_maxmemory_policy = "allkeys-lru"
redis_appendonly       = true
redis_appendfsync      = "everysec"
redis_tcp_keepalive    = 300
redis_timeout          = 0
redis_loglevel         = "notice"

# =============================================================================
# Security Settings (from project statefulset.yaml)
# =============================================================================
redis_readonly_rootfs = true

# =============================================================================
# Network Policy (from project network-policy.yaml)
# =============================================================================
redis_network_policy_enabled = true
redis_custom_network_policy  = false

# =============================================================================
# Metrics
# =============================================================================
redis_metrics_enabled = false

# =============================================================================
# Persistence
# =============================================================================
redis_persistence_enabled       = true
redis_persistence_size          = "5Gi"
redis_persistence_storage_class = ""  # Use default storage class

# =============================================================================
# Credentials
# =============================================================================
store_credentials_in_ssm = true
