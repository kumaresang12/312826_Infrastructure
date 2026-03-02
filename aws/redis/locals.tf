# =============================================================================
# Local Variables
# =============================================================================

locals {
  # SSM Parameter Store prefix
  ssm_prefix = "/${var.environment_name}/riai"

  # EKS cluster name from variable or SSM
  eks_cluster_name = var.eks_cluster_name != "" ? var.eks_cluster_name : data.aws_ssm_parameter.eks_cluster_name[0].value

  # =============================================================================
  # Common tags for all resources
  # Note: CreatedDate is NOT included here because timestamp() changes on every apply
  # and causes resources to be replaced unnecessarily. Set CreatedDate manually if needed.
  # =============================================================================
  common_tags = merge(var.tags, {
    EnvironmentName = var.environment_name
    EnvironmentType = var.environment_type
								
    ClientId        = var.client_id
    Product         = var.product
    Owner           = var.owner
    ManagedBy       = var.managed_by
    Application     = "redis"
  })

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