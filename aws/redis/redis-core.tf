# =============================================================================
# Redis Core Deployment
# =============================================================================
# Deploys Redis using the Bitnami Helm chart
# =============================================================================

# Generate random password if not provided
resource "random_password" "redis_password" {
  count   = var.redis_password == "" ? 1 : 0
  length  = 24
  special = false
}

locals {
  redis_password = var.redis_password != "" ? var.redis_password : random_password.redis_password[0].result
}

# Create namespace for Redis
resource "kubernetes_namespace" "redis" {
  metadata {
    name = var.redis_namespace
    labels = {
      name        = var.redis_namespace
      environment = var.environment_name
      managed-by  = var.managed_by
    }
  }
}

# Deploy Redis using Bitnami Helm chart
resource "helm_release" "redis" {
  name       = var.redis_release_name
  repository = "https://charts.bitnami.com/bitnami"
  chart      = "redis"
  version    = var.redis_chart_version != "" ? var.redis_chart_version : null
  namespace  = kubernetes_namespace.redis.metadata[0].name

  # Wait for the release to be deployed
  wait          = true
  wait_for_jobs = true
  timeout       = 600

  values = [
    yamlencode({
      # Global settings
      global = {
        imageRegistry = ""
        storageClass  = var.redis_persistence_storage_class
      }

      # Image configuration - use 7-alpine
      image = {
        registry   = "docker.io"
        repository = "bitnami/redis"
        tag        = var.redis_image_tag
        pullPolicy = "IfNotPresent"
      }

      # Architecture: standalone or replication
      architecture = var.redis_architecture

      # Authentication
      auth = {
        enabled  = true
        password = local.redis_password
      }

      # Master configuration
      master = {
        resources = {
          requests = {
            memory = var.redis_master_resources.requests.memory
            cpu    = var.redis_master_resources.requests.cpu
          }
          limits = {
            memory = var.redis_master_resources.limits.memory
            cpu    = var.redis_master_resources.limits.cpu
          }
        }
        persistence = {
          enabled      = var.redis_persistence_enabled
          size         = var.redis_persistence_size
          storageClass = var.redis_persistence_storage_class
        }
        service = {
          type = "ClusterIP"
          ports = {
            redis = local.redis_port
          }
        }
      }

      # Replica configuration (only used when architecture is "replication")
      replica = {
        replicaCount = var.redis_architecture == "replication" ? var.redis_replica_count : 0
        resources = {
          requests = {
            memory = var.redis_replica_resources.requests.memory
            cpu    = var.redis_replica_resources.requests.cpu
          }
          limits = {
            memory = var.redis_replica_resources.limits.memory
            cpu    = var.redis_replica_resources.limits.cpu
          }
        }
        persistence = {
          enabled      = var.redis_persistence_enabled
          size         = var.redis_persistence_size
          storageClass = var.redis_persistence_storage_class
        }
      }

      # Metrics (optional)
      metrics = {
        enabled = false
      }

      # Common labels
      commonLabels = {
        environment = var.environment_name
        managed-by  = var.managed_by
        application = "redis"
      }
    })
  ]

  depends_on = [kubernetes_namespace.redis]
}
