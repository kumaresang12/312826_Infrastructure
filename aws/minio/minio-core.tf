# =============================================================================
# MinIO Core Deployment using Helm
# =============================================================================

# Generate random password if not provided
resource "random_password" "minio_root_password" {
  count   = var.minio_root_password == "" ? 1 : 0
  length  = 24
  special = false
}

# Generate random password for service account user
resource "random_password" "minio_svc_user_password" {
  count   = var.minio_svc_user_password == "" ? 1 : 0
  length  = 24
  special = false
}

# Generate random secret for access key
resource "random_password" "minio_access_key_secret" {
  count   = var.minio_access_key_secret == "" ? 1 : 0
  length  = 40
  special = false
}

# Local values for credentials
locals {
  minio_root_password      = var.minio_root_password != "" ? var.minio_root_password : random_password.minio_root_password[0].result
  minio_svc_user_password  = var.minio_svc_user_password != "" ? var.minio_svc_user_password : random_password.minio_svc_user_password[0].result
  minio_access_key_secret  = var.minio_access_key_secret != "" ? var.minio_access_key_secret : random_password.minio_access_key_secret[0].result
}

# Create namespace
resource "kubernetes_namespace" "minio" {
  metadata {
    name = var.minio_namespace
    labels = {
      "app.kubernetes.io/name"       = "minio"
      "app.kubernetes.io/managed-by" = var.managed_by
    }
  }

  lifecycle {
    ignore_changes = [
      # Dynatrace OneAgent Operator adds this label dynamically
      metadata[0].labels["dynakube.internal.dynatrace.com/instance"],
    ]
  }
}

# Create secret for MinIO credentials
resource "kubernetes_secret" "minio_credentials" {
  metadata {
    name      = "${var.minio_release_name}-credentials"
    namespace = kubernetes_namespace.minio.metadata[0].name
  }

  data = {
    rootUser     = var.minio_root_user
    rootPassword = local.minio_root_password
  }

  type = "Opaque"
}

# Deploy MinIO using Helm
resource "helm_release" "minio" {
  name       = var.minio_release_name
  repository = "https://charts.min.io/"
  chart      = "minio"
  version    = var.minio_chart_version != "" ? var.minio_chart_version : null
  namespace  = kubernetes_namespace.minio.metadata[0].name

  # Wait for deployment to complete
  wait    = true
  timeout = 600

  # Mode configuration
  set {
    name  = "mode"
    value = var.minio_mode
  }

  # Replicas (for distributed mode)
  set {
    name  = "replicas"
    value = var.minio_replicas
  }

  # Use existing secret for credentials
  set {
    name  = "existingSecret"
    value = kubernetes_secret.minio_credentials.metadata[0].name
  }

  # Storage configuration
  set {
    name  = "persistence.enabled"
    value = "true"
  }

  set {
    name  = "persistence.size"
    value = var.minio_storage_size
  }

  dynamic "set" {
    for_each = var.minio_storage_class != "" ? [1] : []
    content {
      name  = "persistence.storageClass"
      value = var.minio_storage_class
    }
  }

  # Resource requests
  set {
    name  = "resources.requests.memory"
    value = var.minio_requests_memory
  }

  set {
    name  = "resources.requests.cpu"
    value = var.minio_requests_cpu
  }

  # Resource limits
  set {
    name  = "resources.limits.memory"
    value = var.minio_limits_memory
  }

  set {
    name  = "resources.limits.cpu"
    value = var.minio_limits_cpu
  }

  # Service configuration
  set {
    name  = "service.type"
    value = var.minio_service_type
  }

  set {
    name  = "service.port"
    value = var.minio_service_port
  }

  # Console configuration
  set {
    name  = "consoleService.type"
    value = var.minio_service_type
  }

  set {
    name  = "consoleService.port"
    value = var.minio_console_port
  }

  # =============================================================================
  # Console Sub-Path Configuration
  # =============================================================================
  # When running behind a reverse proxy with a sub-path, MinIO Console needs
  # to know its external URL so it can generate correct asset paths.

  # Set the browser redirect URL when ALB integration is enabled
  dynamic "set" {
    for_each = var.enable_alb_integration && var.domain_name != "" ? [1] : []
    content {
      name  = "environment.MINIO_BROWSER_REDIRECT_URL"
      value = "https://${var.environment_name}.${var.domain_name}/minio-console"
    }
  }

  # =============================================================================
  # Dedicated Subdomain for S3 API (Presigned URLs)
  # =============================================================================
  # When enabled, set MINIO_SERVER_URL so MinIO generates presigned URLs with
  # the correct external hostname (<environment_name>-minio.<domain_name>).
  # Without this, presigned URL signatures will not match.

  dynamic "set" {
    for_each = var.enable_minio_api_subdomain && var.domain_name != "" ? [1] : []
    content {
      name  = "environment.MINIO_SERVER_URL"
      value = "https://${var.environment_name}-minio.${var.domain_name}"
    }
  }

  # Auto-create buckets
  dynamic "set" {
    for_each = var.minio_default_buckets != "" ? [1] : []
    content {
      name  = "buckets"
      value = var.minio_default_buckets
    }
  }

  # =============================================================================
  # Service Account User & Access Key Configuration
  # =============================================================================
  # Hierarchy:
  #   Root User (admin)
  #     └── Service Account User (minio-svc) - created via users[]
  #           └── Access Key (minio-svc-key) - created via svcaccts[]
  #
  # NOTE: Using 'values' block with YAML instead of individual 'set' blocks
  # because Helm provider doesn't handle array indexing correctly with 'set'.
  # =============================================================================

  values = [
    yamlencode(merge(
      {
        # First create the service account user
        users = [
          {
            accessKey = var.minio_svc_user_name
            secretKey = local.minio_svc_user_password
            policy    = var.minio_svc_user_policy
          }
        ]
        # Then create an access key for that user
        svcaccts = [
          {
            accessKey = var.minio_access_key_id
            secretKey = local.minio_access_key_secret
            user      = var.minio_svc_user_name
          }
        ]
      },
      # Conditional: Set Recreate strategy only for standalone/single-node MinIO
      # to avoid PVC deadlock with RWO volumes during rolling updates.
      # Distributed mode keeps RollingUpdate for zero-downtime updates.
      var.minio_mode == "standalone" || var.minio_replicas == 1 ? {
        deploymentUpdate = {
          type           = "Recreate"
          maxUnavailable = 0
          maxSurge       = 0
        }
      } : {}
    ))
  ]

  depends_on = [
    kubernetes_namespace.minio,
    kubernetes_secret.minio_credentials
  ]
}
