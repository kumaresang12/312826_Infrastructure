# =============================================================================
# Temporal Web TLS-termination proxy (azure-362 end-to-end TLS)
# =============================================================================
# The Temporal Web UI is delivered by the upstream Helm chart and serves plain
# HTTP; the chart does not expose a way to add a TLS sidecar. To satisfy the
# azure-362 policy (every AGIC backend must use protocol=Https) without forking
# the chart, this deploys a small nginx reverse proxy that terminates TLS on
# 8443 using the backend certificate azure/foundation published to Key Vault and
# forwards to the ${release}-web ClusterIP over in-cluster HTTP. The AGIC Ingress
# then points at this proxy service with backend-protocol=https.
#
# All resources are gated on var.enable_backend_https so Temporal can run
# HTTP-only until the end-to-end TLS switch is flipped (together with Keycloak
# and the foundation gateway toggle).
# =============================================================================

locals {
  tls_proxy_name    = "temporal-web-tls"
  temporal_web_host = "${var.temporal_release_name}-web"

  tls_proxy_nginx_conf = <<-EOT
    server {
      listen 8443 ssl;
      server_name ${var.appgw_backend_hostname};

      ssl_certificate     /etc/nginx/tls/tls.crt;
      ssl_certificate_key /etc/nginx/tls/tls.key;
      ssl_protocols       TLSv1.2 TLSv1.3;

      location / {
        proxy_pass http://${local.temporal_web_host}:${var.temporal_web_port};
        proxy_http_version 1.1;
        proxy_set_header Host              $host;
        proxy_set_header X-Real-IP         $remote_addr;
        proxy_set_header X-Forwarded-For   $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto https;
        proxy_set_header Upgrade           $http_upgrade;
        proxy_set_header Connection        "upgrade";
      }
    }
  EOT
}

# Backend cert/key from the shared Key Vault (published by azure/foundation).
resource "kubernetes_secret" "temporal_backend_tls" {
  count = var.enable_backend_https ? 1 : 0

  metadata {
    name      = "temporal-backend-tls"
    namespace = kubernetes_namespace.temporal.metadata[0].name
  }

  type = "kubernetes.io/tls"

  data = {
    "tls.crt" = data.azurerm_key_vault_secret.backend_tls["cert_pem"].value
    "tls.key" = data.azurerm_key_vault_secret.backend_tls["key_pem"].value
  }

  depends_on = [kubernetes_namespace.temporal]
}

resource "kubernetes_config_map" "temporal_tls_proxy" {
  count = var.enable_backend_https ? 1 : 0

  metadata {
    name      = "${local.tls_proxy_name}-conf"
    namespace = kubernetes_namespace.temporal.metadata[0].name
  }

  data = {
    "default.conf" = local.tls_proxy_nginx_conf
  }

  depends_on = [kubernetes_namespace.temporal]
}

resource "kubernetes_deployment" "temporal_tls_proxy" {
  count = var.enable_backend_https ? 1 : 0

  metadata {
    name      = local.tls_proxy_name
    namespace = kubernetes_namespace.temporal.metadata[0].name
    labels = {
      app = local.tls_proxy_name
    }
  }

  spec {
    replicas = 1

    selector {
      match_labels = {
        app = local.tls_proxy_name
      }
    }

    template {
      metadata {
        labels = {
          app = local.tls_proxy_name
        }
      }

      spec {
        automount_service_account_token = false

        security_context {
          run_as_non_root = true
          run_as_user     = 101
          seccomp_profile {
            type = "RuntimeDefault"
          }
        }

        container {
          name  = "nginx"
          image = "nginxinc/nginx-unprivileged:1.27-alpine"

          port {
            name           = "https"
            container_port = 8443
          }

          security_context {
            allow_privilege_escalation = false
            read_only_root_filesystem  = false
            capabilities {
              drop = ["ALL"]
            }
          }

          volume_mount {
            name       = "nginx-conf"
            mount_path = "/etc/nginx/conf.d/default.conf"
            sub_path   = "default.conf"
            read_only  = true
          }

          volume_mount {
            name       = "backend-tls"
            mount_path = "/etc/nginx/tls"
            read_only  = true
          }

          readiness_probe {
            http_get {
              path   = "/temporal"
              port   = 8443
              scheme = "HTTPS"
            }
            initial_delay_seconds = 5
            period_seconds        = 10
          }

          resources {
            requests = {
              cpu    = "25m"
              memory = "32Mi"
            }
            limits = {
              cpu    = "200m"
              memory = "128Mi"
            }
          }
        }

        volume {
          name = "nginx-conf"
          config_map {
            name = kubernetes_config_map.temporal_tls_proxy[0].metadata[0].name
          }
        }

        volume {
          name = "backend-tls"
          secret {
            secret_name = kubernetes_secret.temporal_backend_tls[0].metadata[0].name
          }
        }
      }
    }
  }

  depends_on = [helm_release.temporal]
}

resource "kubernetes_service" "temporal_tls_proxy" {
  count = var.enable_backend_https ? 1 : 0

  metadata {
    name      = local.tls_proxy_name
    namespace = kubernetes_namespace.temporal.metadata[0].name
    labels = {
      app = local.tls_proxy_name
    }
  }

  spec {
    selector = {
      app = local.tls_proxy_name
    }

    port {
      name        = "https"
      port        = 8443
      target_port = 8443
    }

    type = "ClusterIP"
  }
}
