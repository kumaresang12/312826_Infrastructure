# =============================================================================
# AWS Configuration
# =============================================================================

variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "environment_name" {
  description = "Environment name used for SSM parameter paths (e.g., devops03, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Environment type (sandbox, development, staging, production)"
  type        = string
  default     = "sandbox"
}

variable "eks_cluster_name" {
  description = "EKS Cluster name - if empty, read from SSM"
  type        = string
  default     = ""
}

# =============================================================================
# Redis Configuration
# =============================================================================

variable "redis_namespace" {
  description = "Kubernetes namespace for Redis"
  type        = string
  default     = "redis"
}

variable "redis_release_name" {
  description = "Helm release name for Redis"
  type        = string
  default     = "redis"
}

variable "redis_chart_version" {
  description = "Bitnami Redis Helm chart version (empty string uses latest)"
  type        = string
  default     = ""
}

# Note: redis_image_tag is disabled - Helm chart automatically selects compatible image
# Overriding can cause ImagePullBackOff if tag doesn't exist
# variable "redis_image_tag" {
#   description = "Redis Docker image tag (Bitnami format)"
#   type        = string
#   default     = "7.4.1-debian-12-r3"
# }

variable "redis_architecture" {
  description = "Redis architecture: standalone or replication"
  type        = string
  default     = "standalone"
  validation {
    condition     = contains(["standalone", "replication"], var.redis_architecture)
    error_message = "redis_architecture must be 'standalone' or 'replication'"
  }
}

# =============================================================================
# Redis Credentials
# =============================================================================

variable "redis_password" {
  description = "Redis password (if empty, a random password will be generated)"
  type        = string
  default     = ""
  sensitive   = true
}

variable "store_credentials_in_ssm" {
  description = "Store Redis credentials in SSM Parameter Store"
  type        = bool
  default     = true
}

# =============================================================================
# Redis Resources
# =============================================================================

variable "redis_replica_count" {
  description = "Number of Redis replicas (only for replication architecture)"
  type        = number
  default     = 1
}

variable "redis_master_resources" {
  description = "Resource limits and requests for Redis master"
  type = object({
    requests = object({
      memory = string
      cpu    = string
    })
    limits = object({
      memory = string
      cpu    = string
    })
  })
  default = {
    requests = {
      memory = "128Mi"
      cpu    = "100m"
    }
    limits = {
      memory = "256Mi"
      cpu    = "250m"
    }
  }
}

variable "redis_replica_resources" {
  description = "Resource limits and requests for Redis replicas"
  type = object({
    requests = object({
      memory = string
      cpu    = string
    })
    limits = object({
      memory = string
      cpu    = string
    })
  })
  default = {
    requests = {
      memory = "128Mi"
      cpu    = "100m"
    }
    limits = {
      memory = "256Mi"
      cpu    = "250m"
    }
  }
}

# =============================================================================
# Redis Persistence
# =============================================================================

variable "redis_persistence_enabled" {
  description = "Enable persistence using PVC"
  type        = bool
  default     = true
}

variable "redis_persistence_size" {
  description = "PVC Storage Request for Redis data volume"
  type        = string
  default     = "5Gi"
}

variable "redis_persistence_storage_class" {
  description = "PVC Storage Class for Redis data volume (empty string uses the cluster's default StorageClass)"
  type        = string
  default     = ""
}

# =============================================================================
# Tagging
# =============================================================================

variable "client_id" {
  description = "Client identifier for resource tagging"
  type        = string
  default     = ""
}

variable "product" {
  description = "Product name for resource tagging"
  type        = string
  default     = ""
}

variable "owner" {
  description = "Owner for resource tagging"
  type        = string
  default     = ""
}

variable "managed_by" {
  description = "Managed by for resource tagging"
  type        = string
  default     = "opentofu"
}

variable "tags" {
  description = "Additional tags to apply to all resources"
  type        = map(string)
  default     = {}
}

# =============================================================================
# Redis Configuration (based on project configmap.yaml)
# Memory management, persistence, security, performance settings
# =============================================================================

variable "redis_maxmemory" {
  description = "Maximum memory Redis will use (e.g., 256mb, 1gb)"
  type        = string
  default     = "256mb"
}

variable "redis_maxmemory_policy" {
  description = "Policy for key eviction when maxmemory is reached"
  type        = string
  default     = "allkeys-lru"
  validation {
    condition = contains([
      "volatile-lru", "allkeys-lru", "volatile-lfu", "allkeys-lfu",
      "volatile-random", "allkeys-random", "volatile-ttl", "noeviction"
    ], var.redis_maxmemory_policy)
    error_message = "Invalid maxmemory-policy. Must be one of: volatile-lru, allkeys-lru, volatile-lfu, allkeys-lfu, volatile-random, allkeys-random, volatile-ttl, noeviction"
  }
}

variable "redis_appendonly" {
  description = "Enable AOF (Append Only File) persistence"
  type        = bool
  default     = true
}

variable "redis_appendfsync" {
  description = "AOF fsync policy: always, everysec, no"
  type        = string
  default     = "everysec"
  validation {
    condition     = contains(["always", "everysec", "no"], var.redis_appendfsync)
    error_message = "redis_appendfsync must be 'always', 'everysec', or 'no'"
  }
}

variable "redis_tcp_keepalive" {
  description = "TCP keepalive interval in seconds (0 to disable)"
  type        = number
  default     = 300
}

variable "redis_timeout" {
  description = "Close connection after client is idle for N seconds (0 to disable)"
  type        = number
  default     = 0
}

variable "redis_loglevel" {
  description = "Redis log level: debug, verbose, notice, warning"
  type        = string
  default     = "notice"
  validation {
    condition     = contains(["debug", "verbose", "notice", "warning"], var.redis_loglevel)
    error_message = "redis_loglevel must be 'debug', 'verbose', 'notice', or 'warning'"
  }
}

# =============================================================================
# Security Context (based on project statefulset.yaml)
# =============================================================================

variable "redis_readonly_rootfs" {
  description = "Use read-only root filesystem for Redis containers"
  type        = bool
  default     = true
}

# =============================================================================
# Network Policy (based on project network-policy.yaml)
# =============================================================================

variable "redis_network_policy_enabled" {
  description = "Enable NetworkPolicy for Redis (restrict access to reinvention-ai namespaces)"
  type        = bool
  default     = true
}

variable "redis_custom_network_policy" {
  description = "Create additional custom NetworkPolicy resource for fine-grained control"
  type        = bool
  default     = false
}

# =============================================================================
# Metrics
# =============================================================================

variable "redis_metrics_enabled" {
  description = "Enable Prometheus metrics exporter"
  type        = bool
  default     = false
}