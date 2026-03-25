# =============================================================================
# MinIO Ingress via NGINX Ingress Controller
# =============================================================================
# Routes traffic through nginx-ingress which can rewrite paths.
# This allows MinIO Console to run under /minio-console/ while MinIO 
# internally receives requests on /.
#
# Traffic flow:
#   ALB (/minio-console/*) -> nginx-ingress -> MinIO Console (/)
#   ALB (/minio/*)         -> nginx-ingress -> MinIO API (/)
#
# The nginx-ingress controller handles the path rewriting.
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
      "nginx.ingress.kubernetes.io/permanent-redirect"    = "https://$host/minio-console/"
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

# -----------------------------------------------------------------------------
# Ingress for MinIO API (S3-compatible)
# -----------------------------------------------------------------------------
resource "kubernetes_ingress_v1" "minio_api" {
  count = var.enable_alb_integration && var.use_nginx_ingress && var.expose_minio_api ? 1 : 0

  metadata {
    name      = "${var.minio_release_name}-api-ingress"
    namespace = kubernetes_namespace.minio.metadata[0].name

    annotations = {
      # Use nginx ingress class
      "kubernetes.io/ingress.class" = var.nginx_ingress_class_name

      # Rewrite /minio/(.*) to /$1
      "nginx.ingress.kubernetes.io/rewrite-target" = "/$1"

      # Use regex for path matching
      "nginx.ingress.kubernetes.io/use-regex" = "true"

      # Large body size for S3 uploads
      "nginx.ingress.kubernetes.io/proxy-body-size" = "0"
      "nginx.ingress.kubernetes.io/proxy-buffering" = "off"

      # Extended timeouts for large file transfers
      "nginx.ingress.kubernetes.io/proxy-read-timeout"    = "3600"
      "nginx.ingress.kubernetes.io/proxy-send-timeout"    = "3600"
      "nginx.ingress.kubernetes.io/proxy-connect-timeout" = "60"
    }

    labels = {
      "app.kubernetes.io/name"       = "minio"
      "app.kubernetes.io/component"  = "api-ingress"
      "app.kubernetes.io/managed-by" = var.managed_by
    }
  }

  spec {
    ingress_class_name = var.nginx_ingress_class_name

    rule {
      http {
        path {
          # Capture everything after /minio/
          path      = "/minio/(.*)"
          path_type = "ImplementationSpecific"

          backend {
            service {
              name = var.minio_release_name
              port {
                number = var.minio_service_port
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
# Ingress to redirect /minio to /minio/
# -----------------------------------------------------------------------------
resource "kubernetes_ingress_v1" "minio_api_redirect" {
  count = var.enable_alb_integration && var.use_nginx_ingress && var.expose_minio_api ? 1 : 0

  metadata {
    name      = "${var.minio_release_name}-api-redirect"
    namespace = kubernetes_namespace.minio.metadata[0].name

    annotations = {
      "kubernetes.io/ingress.class"                       = var.nginx_ingress_class_name
      "nginx.ingress.kubernetes.io/permanent-redirect"    = "https://$host/minio/"
    }

    labels = {
      "app.kubernetes.io/name"       = "minio"
      "app.kubernetes.io/component"  = "api-redirect"
      "app.kubernetes.io/managed-by" = var.managed_by
    }
  }

  spec {
    ingress_class_name = var.nginx_ingress_class_name

    rule {
      http {
        path {
          path      = "/minio"
          path_type = "Exact"

          backend {
            service {
              name = var.minio_release_name
              port {
                number = var.minio_service_port
              }
            }
          }
        }
      }
    }
  }

  depends_on = [helm_release.minio]
}

# =============================================================================
# Dedicated Subdomain Ingress for MinIO S3 API (Presigned URLs)
# =============================================================================
# When enable_minio_api_subdomain is true, this creates a host-based ingress
# that routes <environment_name>-minio.<domain_name> directly to the MinIO API
# service WITHOUT any path rewriting. This is required because S3 presigned
# URLs include the path in the signature, and any path prefix would break
# signature validation.
#
# Traffic flow:
#   ALB (host: <env>-minio.<domain>) -> nginx-ingress -> MinIO API (/)
# =============================================================================

resource "kubernetes_ingress_v1" "minio_api_subdomain" {
  count = var.enable_alb_integration && var.use_nginx_ingress && var.enable_minio_api_subdomain && var.domain_name != "" ? 1 : 0

  metadata {
    name      = "${var.minio_release_name}-api-subdomain-ingress"
    namespace = kubernetes_namespace.minio.metadata[0].name

    annotations = {
      # Use nginx ingress class
      "kubernetes.io/ingress.class" = var.nginx_ingress_class_name

      # NO rewrite-target - requests go to MinIO at the same path
      # This is critical for presigned URL signature validation

      # Large body size for S3 uploads
      "nginx.ingress.kubernetes.io/proxy-body-size" = "0"
      "nginx.ingress.kubernetes.io/proxy-buffering" = "off"

      # Extended timeouts for large file transfers
      "nginx.ingress.kubernetes.io/proxy-read-timeout"    = "3600"
      "nginx.ingress.kubernetes.io/proxy-send-timeout"    = "3600"
      "nginx.ingress.kubernetes.io/proxy-connect-timeout" = "60"
    }

    labels = {
      "app.kubernetes.io/name"       = "minio"
      "app.kubernetes.io/component"  = "api-subdomain-ingress"
      "app.kubernetes.io/managed-by" = var.managed_by
    }
  }

  spec {
    ingress_class_name = var.nginx_ingress_class_name

    rule {
      host = "${var.environment_name}-minio.${var.domain_name}"

      http {
        path {
          path      = "/"
          path_type = "Prefix"

          backend {
            service {
              name = var.minio_release_name
              port {
                number = var.minio_service_port
              }
            }
          }
        }
      }
    }
  }

  depends_on = [helm_release.minio]
}
