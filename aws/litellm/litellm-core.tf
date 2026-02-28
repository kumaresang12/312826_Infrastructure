# =============================================================================
# LiteLLM Proxy Deployment
# =============================================================================
# LiteLLM ist ein Proxy für LLM APIs (OpenAI, Azure, Anthropic, etc.)
# Es gibt kein offizielles Helm Chart, daher wird es via Kubernetes 
# Deployment/Service deployed.
# =============================================================================

# Namespace für LiteLLM
resource "kubernetes_namespace" "litellm" {
  count = var.create_namespace ? 1 : 0

  metadata {
    name = var.litellm_namespace
    labels = {
      "app.kubernetes.io/name"       = "litellm"
      "app.kubernetes.io/managed-by" = "terraform"
    }
  }
}

# Secret für LiteLLM Master Key und API Keys
resource "kubernetes_secret" "litellm_secrets" {
  metadata {
    name      = "${var.litellm_release_name}-secrets"
    namespace = var.litellm_namespace
  }

  data = merge(
    {
      "LITELLM_MASTER_KEY" = var.litellm_master_key
    },
    var.litellm_api_keys
  )

  depends_on = [kubernetes_namespace.litellm]
}

# ConfigMap für LiteLLM Konfiguration
resource "kubernetes_config_map" "litellm_config" {
  metadata {
    name      = "${var.litellm_release_name}-config"
    namespace = var.litellm_namespace
  }

  data = {
    "config.yaml" = var.litellm_config_yaml != "" ? var.litellm_config_yaml : yamlencode({
      model_list = var.litellm_model_list
      general_settings = {
        master_key = "os.environ/LITELLM_MASTER_KEY"
      }
    })
  }

  depends_on = [kubernetes_namespace.litellm]
}

# LiteLLM Deployment
resource "kubernetes_deployment" "litellm" {
  metadata {
    name      = var.litellm_release_name
    namespace = var.litellm_namespace
    labels = {
      "app.kubernetes.io/name"       = "litellm"
      "app.kubernetes.io/instance"   = var.litellm_release_name
      "app.kubernetes.io/managed-by" = "terraform"
    }
  }

  spec {
    replicas = var.litellm_replicas

    selector {
      match_labels = {
        "app.kubernetes.io/name"     = "litellm"
        "app.kubernetes.io/instance" = var.litellm_release_name
      }
    }

    template {
      metadata {
        labels = {
          "app.kubernetes.io/name"     = "litellm"
          "app.kubernetes.io/instance" = var.litellm_release_name
        }
        annotations = {
          "checksum/config" = sha256(kubernetes_config_map.litellm_config.data["config.yaml"])
        }
      }

      spec {
        service_account_name = var.litellm_service_account_name

        container {
          name  = "litellm"
          image = "${var.litellm_image_repository}:${var.litellm_image_tag}"

          port {
            container_port = var.litellm_service_port
            name           = "http"
            protocol       = "TCP"
          }

          # Environment Variables aus Secret
          env_from {
            secret_ref {
              name = kubernetes_secret.litellm_secrets.metadata[0].name
            }
          }

          # Zusätzliche Umgebungsvariablen
          dynamic "env" {
            for_each = var.litellm_extra_env
            content {
              name  = env.key
              value = env.value
            }
          }

          # Database URL wenn aktiviert
          dynamic "env" {
            for_each = var.litellm_use_database && local.database_url != "" ? [1] : []
            content {
              name  = "DATABASE_URL"
              value = local.database_url
            }
          }

          # Redis URL wenn aktiviert
          dynamic "env" {
            for_each = var.litellm_use_redis ? [1] : []
            content {
              name  = "REDIS_URL"
              value = data.aws_ssm_parameter.redis_url[0].value
            }
          }

          # Config File Location
          env {
            name  = "LITELLM_CONFIG_PATH"
            value = "/app/config.yaml"
          }

          volume_mount {
            name       = "config"
            mount_path = "/app/config.yaml"
            sub_path   = "config.yaml"
            read_only  = true
          }

          resources {
            requests = {
              cpu    = var.litellm_resources.requests.cpu
              memory = var.litellm_resources.requests.memory
            }
            limits = {
              cpu    = var.litellm_resources.limits.cpu
              memory = var.litellm_resources.limits.memory
            }
          }

          liveness_probe {
            http_get {
              path = "/health"
              port = var.litellm_service_port
            }
            initial_delay_seconds = 30
            period_seconds        = 10
            timeout_seconds       = 5
            failure_threshold     = 3
          }

          readiness_probe {
            http_get {
              path = "/health/readiness"
              port = var.litellm_service_port
            }
            initial_delay_seconds = 10
            period_seconds        = 5
            timeout_seconds       = 3
            failure_threshold     = 3
          }

          image_pull_policy = "IfNotPresent"
        }

        volume {
          name = "config"
          config_map {
            name = kubernetes_config_map.litellm_config.metadata[0].name
          }
        }

        dynamic "image_pull_secrets" {
          for_each = var.litellm_image_pull_secrets
          content {
            name = image_pull_secrets.value
          }
        }

        dynamic "toleration" {
          for_each = var.litellm_tolerations
          content {
            key      = toleration.value.key
            operator = toleration.value.operator
            value    = lookup(toleration.value, "value", null)
            effect   = toleration.value.effect
          }
        }

        dynamic "affinity" {
          for_each = length(var.litellm_node_affinity) > 0 ? [1] : []
          content {
            node_affinity {
              required_during_scheduling_ignored_during_execution {
                node_selector_term {
                  dynamic "match_expressions" {
                    for_each = var.litellm_node_affinity
                    content {
                      key      = match_expressions.value.key
                      operator = match_expressions.value.operator
                      values   = match_expressions.value.values
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  depends_on = [kubernetes_namespace.litellm]
}

# LiteLLM Service
resource "kubernetes_service" "litellm" {
  metadata {
    name      = var.litellm_release_name
    namespace = var.litellm_namespace
    labels = {
      "app.kubernetes.io/name"       = "litellm"
      "app.kubernetes.io/instance"   = var.litellm_release_name
      "app.kubernetes.io/managed-by" = "terraform"
    }
    annotations = var.litellm_service_annotations
  }

  spec {
    type = var.litellm_service_type

    selector = {
      "app.kubernetes.io/name"     = "litellm"
      "app.kubernetes.io/instance" = var.litellm_release_name
    }

    port {
      name        = "http"
      port        = var.litellm_service_port
      target_port = var.litellm_service_port
      protocol    = "TCP"
    }
  }

  depends_on = [kubernetes_deployment.litellm]
}

# Optional: Ingress für externe Zugriffe
resource "kubernetes_ingress_v1" "litellm" {
  count = var.litellm_ingress_enabled ? 1 : 0

  metadata {
    name      = "${var.litellm_release_name}-ingress"
    namespace = var.litellm_namespace
    annotations = merge(
      {
        "kubernetes.io/ingress.class" = var.litellm_ingress_class
      },
      var.litellm_ingress_annotations
    )
  }

  spec {
    dynamic "tls" {
      for_each = var.litellm_ingress_tls_enabled ? [1] : []
      content {
        hosts       = [var.litellm_ingress_host]
        secret_name = var.litellm_ingress_tls_secret
      }
    }

    rule {
      host = var.litellm_ingress_host

      http {
        path {
          path      = var.litellm_ingress_path
          path_type = "Prefix"

          backend {
            service {
              name = kubernetes_service.litellm.metadata[0].name
              port {
                number = var.litellm_service_port
              }
            }
          }
        }
      }
    }
  }

  depends_on = [kubernetes_service.litellm]
}

# Optional: HorizontalPodAutoscaler
resource "kubernetes_horizontal_pod_autoscaler_v2" "litellm" {
  count = var.litellm_hpa_enabled ? 1 : 0

  metadata {
    name      = "${var.litellm_release_name}-hpa"
    namespace = var.litellm_namespace
  }

  spec {
    scale_target_ref {
      api_version = "apps/v1"
      kind        = "Deployment"
      name        = kubernetes_deployment.litellm.metadata[0].name
    }

    min_replicas = var.litellm_hpa_min_replicas
    max_replicas = var.litellm_hpa_max_replicas

    metric {
      type = "Resource"
      resource {
        name = "cpu"
        target {
          type                = "Utilization"
          average_utilization = var.litellm_hpa_target_cpu
        }
      }
    }

    metric {
      type = "Resource"
      resource {
        name = "memory"
        target {
          type                = "Utilization"
          average_utilization = var.litellm_hpa_target_memory
        }
      }
    }
  }

  depends_on = [kubernetes_deployment.litellm]
}

# Optional: PodDisruptionBudget
resource "kubernetes_pod_disruption_budget_v1" "litellm" {
  count = var.litellm_pdb_enabled ? 1 : 0

  metadata {
    name      = "${var.litellm_release_name}-pdb"
    namespace = var.litellm_namespace
  }

  spec {
    min_available = var.litellm_pdb_min_available

    selector {
      match_labels = {
        "app.kubernetes.io/name"     = "litellm"
        "app.kubernetes.io/instance" = var.litellm_release_name
      }
    }
  }

  depends_on = [kubernetes_deployment.litellm]
}
