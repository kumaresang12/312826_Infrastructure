# =============================================================================
# Redis Core Deployment
# =============================================================================
# Deploys Redis using the Bitnami Helm chart
# Based on project manifests from devops/kubernetes/infrastructure/redis
# Features: 7-alpine image, security context, network policy, custom config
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
      name                           = var.redis_namespace
      environment                    = var.environment_name
      managed-by                     = var.managed_by
      "app.kubernetes.io/name"       = "redis"
      "app.kubernetes.io/component"  = "cache"
      "app.kubernetes.io/part-of"    = "reinvention-ai"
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

      # Image configuration - use 7-alpine (as per project manifests)
      # Note: Using official Redis image (redis:7-alpine) instead of Bitnami's
      # to match project manifests in devops/kubernetes/infrastructure/redis
      image = {
        registry   = "docker.io"
        repository = "redis"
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

      # =======================================================================
      # Redis Configuration (based on project configmap.yaml)
      # Memory management, persistence, security, performance settings
      # =======================================================================
      commonConfiguration = <<-EOT
        # Memory management
        maxmemory ${local.redis_config.maxmemory}
        maxmemory-policy ${local.redis_config.maxmemory_policy}

        # Persistence (AOF)
        appendonly ${local.redis_config.appendonly}
        appendfsync ${local.redis_config.appendfsync}

        # Security
        protected-mode ${local.redis_config.protected_mode}

        # Performance
        tcp-keepalive ${local.redis_config.tcp_keepalive}
        timeout ${local.redis_config.timeout}

        # Logging
        loglevel ${local.redis_config.loglevel}
      EOT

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

        # =======================================================================
        # Security Context (based on project statefulset.yaml)
        # Run as non-root with read-only filesystem
        # =======================================================================
        podSecurityContext = {
          enabled   = true
          fsGroup   = 1000
          runAsUser = 1000
        }
        containerSecurityContext = {
          enabled                = true
          runAsUser              = 1000
          runAsNonRoot           = true
          allowPrivilegeEscalation = false
          readOnlyRootFilesystem = var.redis_readonly_rootfs
          capabilities = {
            drop = ["ALL"]
          }
        }

        # Probes (based on project statefulset.yaml)
        livenessProbe = {
          enabled             = true
          initialDelaySeconds = 15
          periodSeconds       = 10
          timeoutSeconds      = 5
          failureThreshold    = 3
        }
        readinessProbe = {
          enabled             = true
          initialDelaySeconds = 5
          periodSeconds       = 5
          timeoutSeconds      = 3
          failureThreshold    = 3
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

        # Security Context for replicas
        podSecurityContext = {
          enabled   = true
          fsGroup   = 1000
          runAsUser = 1000
        }
        containerSecurityContext = {
          enabled                = true
          runAsUser              = 1000
          runAsNonRoot           = true
          allowPrivilegeEscalation = false
          readOnlyRootFilesystem = var.redis_readonly_rootfs
          capabilities = {
            drop = ["ALL"]
          }
        }
      }

      # Metrics (optional)
      metrics = {
        enabled = var.redis_metrics_enabled
      }

      # Common labels (enhanced with project labels)
      commonLabels = {
        environment                    = var.environment_name
        managed-by                     = var.managed_by
        application                    = "redis"
        "app.kubernetes.io/name"       = "redis"
        "app.kubernetes.io/component"  = "cache"
        "app.kubernetes.io/part-of"    = "reinvention-ai"
      }

      # Network Policy (based on project network-policy.yaml)
      networkPolicy = {
        enabled = var.redis_network_policy_enabled
        allowExternal = false
        ingressNSMatchLabels = {
          "app.kubernetes.io/part-of" = "reinvention-ai"
        }
      }
    })
  ]

  depends_on = [kubernetes_namespace.redis]
}

# =============================================================================
# Additional NetworkPolicy (for more fine-grained control)
# Based on project network-policy.yaml
# =============================================================================
resource "kubernetes_network_policy" "redis_allow_apps" {
  count = var.redis_network_policy_enabled && var.redis_custom_network_policy ? 1 : 0

  metadata {
    name      = "redis-allow-apps"
    namespace = kubernetes_namespace.redis.metadata[0].name
    labels = {
      app = "redis"
    }
  }

  spec {
    pod_selector {
      match_labels = {
        "app.kubernetes.io/name" = "redis"
      }
    }

    policy_types = ["Ingress"]

    ingress {
      from {
        namespace_selector {
          match_labels = {
            "app.kubernetes.io/part-of" = "reinvention-ai"
          }
        }
      }

      ports {
        port     = 6379
        protocol = "TCP"
      }
    }
  }

  depends_on = [kubernetes_namespace.redis]
}
