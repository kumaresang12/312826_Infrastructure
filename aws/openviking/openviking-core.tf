# =============================================================================
# OpenViking Deployment using Helm
# =============================================================================
# Deploys OpenViking vector database server on EKS using the official Helm chart
# Reference: https://github.com/volcengine/OpenViking/tree/main/deploy/helm
#
# Note: The Helm chart is not published to a registry. The workflow clones
# the OpenViking repository at the specified version tag and installs from
# the local chart path in that checkout.
# =============================================================================

# Create Kubernetes namespace for OpenViking
resource "kubernetes_namespace" "openviking" {
  metadata {
    name = var.openviking_namespace
    labels = {
      name             = var.openviking_namespace
      environment      = var.environment_name
      environment_type = var.environment_type
    }
  }
}

# =============================================================================
# Kubernetes Secret for API Keys (if provided)
# =============================================================================

resource "kubernetes_secret" "openviking_api_keys" {
  count = (local.resolved_root_api_key != "" || local.resolved_embedding_api_key != "" || local.resolved_vlm_api_key != "") ? 1 : 0

  metadata {
    name      = "openviking-api-keys"
    namespace = kubernetes_namespace.openviking.metadata[0].name
  }

  data = {
    "root-api-key"      = local.resolved_root_api_key
    "embedding-api-key" = local.resolved_embedding_api_key
    "vlm-api-key"       = local.resolved_vlm_api_key
  }

  type = "Opaque"

  depends_on = [kubernetes_namespace.openviking]
}

# =============================================================================
# OpenViking Helm Release
# =============================================================================
# The chart is installed from a local path. The workflow clones the OpenViking
# repository at the specified version tag before running tofu apply.
# Chart location in repo: deploy/helm/openviking
# =============================================================================

resource "helm_release" "openviking" {
  name       = var.openviking_release_name
  chart      = var.openviking_chart_path
  namespace  = kubernetes_namespace.openviking.metadata[0].name
  timeout    = 600 # 10 minutes

  # =============================================================================
  # Replica Configuration
  # =============================================================================

  set {
    name  = "replicaCount"
    value = var.replica_count
  }

  # =============================================================================
  # Image Configuration
  # =============================================================================

  set {
    name  = "image.repository"
    value = var.openviking_image_repository
  }

  dynamic "set" {
    for_each = var.openviking_image_tag != "" ? [var.openviking_image_tag] : []
    content {
      name  = "image.tag"
      value = set.value
    }
  }

  set {
    name  = "image.pullPolicy"
    value = var.openviking_image_pull_policy
  }

  # =============================================================================
  # Service Configuration
  # =============================================================================

  set {
    name  = "service.type"
    value = var.openviking_service_type
  }

  set {
    name  = "service.port"
    value = var.openviking_service_port
  }

  # AWS Load Balancer annotations (if using LoadBalancer type)
  dynamic "set" {
    for_each = var.openviking_service_type == "LoadBalancer" ? [1] : []
    content {
      name  = "service.annotations.service\\.beta\\.kubernetes\\.io/aws-load-balancer-type"
      value = "external"
    }
  }

  dynamic "set" {
    for_each = var.openviking_service_type == "LoadBalancer" ? [1] : []
    content {
      name  = "service.annotations.service\\.beta\\.kubernetes\\.io/aws-load-balancer-scheme"
      value = "internal"
    }
  }

  dynamic "set" {
    for_each = var.openviking_service_type == "LoadBalancer" ? [1] : []
    content {
      name  = "service.annotations.service\\.beta\\.kubernetes\\.io/aws-load-balancer-nlb-target-type"
      value = "ip"
    }
  }

  # =============================================================================
  # Resource Configuration
  # =============================================================================

  set {
    name  = "resources.requests.cpu"
    value = var.cpu_request
  }

  set {
    name  = "resources.requests.memory"
    value = var.memory_request
  }

  set {
    name  = "resources.limits.cpu"
    value = var.cpu_limit
  }

  set {
    name  = "resources.limits.memory"
    value = var.memory_limit
  }

  # =============================================================================
  # Persistence Configuration (RocksDB)
  # =============================================================================

  set {
    name  = "persistence.enabled"
    value = tostring(var.persistence_enabled)
  }

  set {
    name  = "persistence.size"
    value = var.persistence_size
  }

  set {
    name  = "persistence.storageClass"
    value = var.persistence_storage_class != "" ? var.persistence_storage_class : var.storage_class_name
  }

  # =============================================================================
  # Ingress Configuration
  # =============================================================================

  set {
    name  = "ingress.enabled"
    value = tostring(var.ingress_enabled)
  }

  dynamic "set" {
    for_each = var.ingress_enabled ? [1] : []
    content {
      name  = "ingress.className"
      value = var.ingress_class_name
    }
  }

  dynamic "set" {
    for_each = var.ingress_enabled && var.ingress_host != "" ? [1] : []
    content {
      name  = "ingress.hosts[0].host"
      value = var.ingress_host
    }
  }

  dynamic "set" {
    for_each = var.ingress_enabled && var.ingress_host != "" ? [1] : []
    content {
      name  = "ingress.hosts[0].paths[0].path"
      value = "/"
    }
  }

  dynamic "set" {
    for_each = var.ingress_enabled && var.ingress_host != "" ? [1] : []
    content {
      name  = "ingress.hosts[0].paths[0].pathType"
      value = "Prefix"
    }
  }

  dynamic "set" {
    for_each = var.ingress_enabled && var.ingress_tls_enabled ? [1] : []
    content {
      name  = "ingress.tls[0].hosts[0]"
      value = var.ingress_host
    }
  }

  dynamic "set" {
    for_each = var.ingress_enabled && var.ingress_tls_enabled && var.ingress_tls_secret_name != "" ? [1] : []
    content {
      name  = "ingress.tls[0].secretName"
      value = var.ingress_tls_secret_name
    }
  }

  # =============================================================================
  # API Key Configuration via Environment Variables
  # Reference secrets if created
  # =============================================================================

  # Root API key
  dynamic "set" {
    for_each = local.resolved_root_api_key != "" ? [1] : []
    content {
      name  = "extraEnv[0].name"
      value = "OPENVIKING_ROOT_API_KEY"
    }
  }

  dynamic "set" {
    for_each = local.resolved_root_api_key != "" ? [1] : []
    content {
      name  = "extraEnv[0].valueFrom.secretKeyRef.name"
      value = "openviking-api-keys"
    }
  }

  dynamic "set" {
    for_each = local.resolved_root_api_key != "" ? [1] : []
    content {
      name  = "extraEnv[0].valueFrom.secretKeyRef.key"
      value = "root-api-key"
    }
  }

  # Embedding API key
  dynamic "set" {
    for_each = local.resolved_embedding_api_key != "" ? [1] : []
    content {
      name  = "extraEnv[1].name"
      value = "OPENVIKING_EMBEDDING_API_KEY"
    }
  }

  dynamic "set" {
    for_each = local.resolved_embedding_api_key != "" ? [1] : []
    content {
      name  = "extraEnv[1].valueFrom.secretKeyRef.name"
      value = "openviking-api-keys"
    }
  }

  dynamic "set" {
    for_each = local.resolved_embedding_api_key != "" ? [1] : []
    content {
      name  = "extraEnv[1].valueFrom.secretKeyRef.key"
      value = "embedding-api-key"
    }
  }

  # VLM API key
  dynamic "set" {
    for_each = local.resolved_vlm_api_key != "" ? [1] : []
    content {
      name  = "extraEnv[2].name"
      value = "OPENVIKING_VLM_API_KEY"
    }
  }

  dynamic "set" {
    for_each = local.resolved_vlm_api_key != "" ? [1] : []
    content {
      name  = "extraEnv[2].valueFrom.secretKeyRef.name"
      value = "openviking-api-keys"
    }
  }

  dynamic "set" {
    for_each = local.resolved_vlm_api_key != "" ? [1] : []
    content {
      name  = "extraEnv[2].valueFrom.secretKeyRef.key"
      value = "vlm-api-key"
    }
  }

  # =============================================================================
  # Deployment Strategy
  # Use Recreate to prevent data corruption from multiple pods accessing RocksDB
  # =============================================================================

  set {
    name  = "strategy.type"
    value = "Recreate"
  }

  depends_on = [
    kubernetes_namespace.openviking,
    kubernetes_secret.openviking_api_keys
  ]
}

# =============================================================================
# Get OpenViking Service Information
# =============================================================================

data "kubernetes_service" "openviking" {
  metadata {
    name      = var.openviking_release_name
    namespace = kubernetes_namespace.openviking.metadata[0].name
  }

  depends_on = [helm_release.openviking]
}
