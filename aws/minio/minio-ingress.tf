# =============================================================================
# MinIO Ingress via NGINX Ingress Controller
# =============================================================================
# Routes traffic through nginx-ingress which can rewrite paths.
# This allows MinIO Console to run under /minio-console/ while MinIO 
# internally receives requests on /.
#
# Traffic flow:
#   ALB (/minio-console/*) -> nginx-ingress -> MinIO Console (/)
#
# The nginx-ingress controller handles the path rewriting.
# The MinIO S3 API is served via a dedicated subdomain with a direct ALB
# target group (see minio-alb.tf), bypassing nginx-ingress entirely.
# =============================================================================

# -----------------------------------------------------------------------------
# Ingress for MinIO Console (Web UI)
# -----------------------------------------------------------------------------
resource "kubernetes_ingress_v1" "minio_console" {
  count = var.enable_alb_integration && var.use_nginx_ingress ? 1 : 0

  metadata {
    name      = "${var.minio_release_name}-console-ingress"
    namespace = kubernetes_namespace.minio.metadata[0].name

    annotations = {
      # Use nginx ingress class
      "kubernetes.io/ingress.class" = var.nginx_ingress_class_name

      # Rewrite /minio-console/(.*) to /$1
      # This strips the /minio-console prefix before forwarding to MinIO
      "nginx.ingress.kubernetes.io/rewrite-target" = "/$1"

      # Use regex for path matching
      "nginx.ingress.kubernetes.io/use-regex" = "true"

      # Proxy settings for WebSocket support (MinIO Console uses WebSockets)
      "nginx.ingress.kubernetes.io/proxy-read-timeout"    = "3600"
      "nginx.ingress.kubernetes.io/proxy-send-timeout"    = "3600"
      "nginx.ingress.kubernetes.io/proxy-body-size"       = "0"
      "nginx.ingress.kubernetes.io/proxy-buffering"       = "off"

      # WebSocket support
      "nginx.ingress.kubernetes.io/websocket-services" = "${var.minio_release_name}-console"

      # Preserve host header
      "nginx.ingress.kubernetes.io/upstream-vhost" = "$host"
    }

    labels = {
      "app.kubernetes.io/name"       = "minio"
      "app.kubernetes.io/component"  = "console-ingress"
      "app.kubernetes.io/managed-by" = var.managed_by
    }
  }

  spec {
    ingress_class_name = var.nginx_ingress_class_name

    rule {
      # Match all hosts (ALB handles host routing)
      http {
        path {
          # Capture everything after /minio-console/
          path      = "/minio-console/(.*)"
          path_type = "ImplementationSpecific"

          backend {
            service {
              name = "${var.minio_release_name}-console"
              port {
                number = var.minio_console_port
              }
            }
          }
        }

      }
    }
  }

  depends_on = [helm_release.minio]
}

# -----------------------------------------------------------------------------
# Ingress to redirect /minio-console to /minio-console/
# -----------------------------------------------------------------------------
# Without trailing slash, the rewrite-target doesn't work correctly.
# This ingress redirects /minio-console -> /minio-console/
resource "kubernetes_ingress_v1" "minio_console_redirect" {
  count = var.enable_alb_integration && var.use_nginx_ingress ? 1 : 0

  metadata {
    name      = "${var.minio_release_name}-console-redirect"
    namespace = kubernetes_namespace.minio.metadata[0].name

    annotations = {
      "kubernetes.io/ingress.class"                       = var.nginx_ingress_class_name
      "nginx.ingress.kubernetes.io/permanent-redirect"    = "https://${var.environment_name}-minio.${var.domain_name}/minio-console/"
    }
    }

    labels = {
      "app.kubernetes.io/name"       = "minio"
      "app.kubernetes.io/component"  = "console-redirect"
      "app.kubernetes.io/managed-by" = var.managed_by
    }
  }

  spec {
    ingress_class_name = var.nginx_ingress_class_name

    rule {
      http {
        path {
          path      = "/minio-console"
          path_type = "Exact"

          backend {
            service {
              # This backend won't be used due to redirect, but is required
              name = "${var.minio_release_name}-console"
              port {
                number = var.minio_console_port
              }
            }
          }
        }
      }
    }
  }

  depends_on = [helm_release.minio]
}
