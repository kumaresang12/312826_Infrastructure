# =============================================================================
# Local Variables
# =============================================================================

locals {
  # EKS cluster name from variable or SSM
  eks_cluster_name = var.eks_cluster_name != "" ? var.eks_cluster_name : data.aws_ssm_parameter.eks_cluster_name[0].value

  # Common tags for all resources
  common_tags = {
    Environment = var.environment_name
    Application = "redis"
    ManagedBy   = var.managed_by
    ClientId    = var.client_id
    Product     = var.product
    Owner       = var.owner
  }

  # Redis connection info
  redis_host          = "${var.redis_release_name}-master.${var.redis_namespace}.svc.cluster.local"
  redis_headless_host = "${var.redis_release_name}-headless.${var.redis_namespace}.svc.cluster.local"
  redis_port          = 6379

  # Redis configuration (based on project manifests)
  redis_config = {
    maxmemory          = var.redis_maxmemory
    maxmemory_policy   = var.redis_maxmemory_policy
    appendonly         = var.redis_appendonly ? "yes" : "no"
    appendfsync        = var.redis_appendfsync
    protected_mode     = "yes"
    tcp_keepalive      = var.redis_tcp_keepalive
    timeout            = var.redis_timeout
    loglevel           = var.redis_loglevel
  }
}
