# =============================================================================
# Self-hosted Redis Core Deployment
# =============================================================================
# Deploys Redis using Kubernetes manifests (StatefulSet on EKS).
# This will be decommissioned once all consumers migrate to managed ElastiCache.
# =============================================================================

# Generate random password for Redis
resource "random_password" "redis_password" {
  length  = 24
  special = false
}

# State migration: the original resource used count, new version does not
moved {
  from = random_password.redis_password[0]
  to   = random_password.redis_password
}

# =============================================================================
# Deploy Redis Namespace
# =============================================================================
resource "kubectl_manifest" "redis_namespace" {
  yaml_body = templatefile("${path.module}/redis-config/namespace.yaml", {
    namespace   = var.redis_namespace
    environment = var.environment_name
  })
}

# =============================================================================
# Deploy Redis ConfigMap
# =============================================================================
resource "kubectl_manifest" "redis_configmap" {
  yaml_body = templatefile("${path.module}/redis-config/configmap.yaml", {
    namespace        = var.redis_namespace
    maxmemory        = var.redis_maxmemory
    maxmemory_policy = var.redis_maxmemory_policy
    appendonly       = var.redis_appendonly ? "yes" : "no"
    appendfsync      = var.redis_appendfsync
    tcp_keepalive    = var.redis_tcp_keepalive
    timeout          = var.redis_timeout
    loglevel         = var.redis_loglevel
    redis_password   = local.selfhosted_redis_password
  })

  depends_on = [kubectl_manifest.redis_namespace]
}

# =============================================================================
# Deploy Redis Secret
# =============================================================================
resource "kubectl_manifest" "redis_secret" {
  yaml_body = templatefile("${path.module}/redis-config/secret.yaml", {
    namespace          = var.redis_namespace
    redis_password_b64 = base64encode(local.selfhosted_redis_password)
  })

  depends_on = [kubectl_manifest.redis_namespace]
}

# =============================================================================
# Deploy Redis Service
# =============================================================================
resource "kubectl_manifest" "redis_service" {
  yaml_body = templatefile("${path.module}/redis-config/service.yaml", {
    namespace = var.redis_namespace
  })

  depends_on = [
    kubectl_manifest.redis_namespace,
    kubectl_manifest.redis_configmap,
    kubectl_manifest.redis_secret
  ]
}

# =============================================================================
# Deploy Redis StatefulSet
# =============================================================================
resource "kubectl_manifest" "redis_statefulset" {
  yaml_body = templatefile("${path.module}/redis-config/statefulset.yaml", {
    namespace        = var.redis_namespace
    image_tag        = var.redis_image_tag
    readonly_rootfs  = var.redis_readonly_rootfs ? "true" : "false"
    requests_memory  = var.redis_master_resources.requests.memory
    requests_cpu     = var.redis_master_resources.requests.cpu
    limits_memory    = var.redis_master_resources.limits.memory
    limits_cpu       = var.redis_master_resources.limits.cpu
    storage_class    = var.redis_persistence_storage_class
    persistence_size = var.redis_persistence_size
  })

  depends_on = [
    kubectl_manifest.redis_namespace,
    kubectl_manifest.redis_configmap,
    kubectl_manifest.redis_secret,
    kubectl_manifest.redis_service
  ]
}

# =============================================================================
# Deploy Redis NetworkPolicy (optional)
# =============================================================================
resource "kubectl_manifest" "redis_network_policy" {
  count = var.redis_network_policy_enabled ? 1 : 0

  yaml_body = templatefile("${path.module}/redis-config/network-policy.yaml", {
    namespace = var.redis_namespace
  })

  depends_on = [
    kubectl_manifest.redis_namespace,
    kubectl_manifest.redis_statefulset
  ]
}
