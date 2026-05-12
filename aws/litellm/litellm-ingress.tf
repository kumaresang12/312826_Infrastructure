# =============================================================================
# LiteLLM Ingress via NGINX Ingress Controller
# =============================================================================
# Routes traffic through nginx-ingress which can rewrite paths.
# This allows LiteLLM to run under /litellm/ while LiteLLM internally
# receives requests on /.
#
# Traffic flow:
#   ALB (/litellm/*) -> nginx-ingress target group -> nginx-ingress -> LiteLLM (/)
#
# The nginx-ingress controller handles the path rewriting.
# =============================================================================

# -----------------------------------------------------------------------------
# Ingress for LiteLLM (API and UI)
# -----------------------------------------------------------------------------
resource "kubernetes_ingress_v1" "litellm" {
  count = var.enable_alb_integration && var.use_nginx_ingress ? 1 : 0

  metadata {
    name      = "${var.litellm_release_name}-ingress"
    namespace = var.litellm_namespace

    annotations = {
      # Use nginx ingress class
      "kubernetes.io/ingress.class" = var.nginx_ingress_class_name

      # Rewrite /litellm/(.*) to /$1
      # This strips the /litellm prefix before forwarding to LiteLLM
      "nginx.ingress.kubernetes.io/rewrite-target" = "/$1"

      # Use regex for path matching
      "nginx.ingress.kubernetes.io/use-regex" = "true"

      # Proxy settings for long-running LLM requests
      "nginx.ingress.kubernetes.io/proxy-read-timeout"    = "600"
      "nginx.ingress.kubernetes.io/proxy-send-timeout"    = "600"
      "nginx.ingress.kubernetes.io/proxy-body-size"       = "100m"
      "nginx.ingress.kubernetes.io/proxy-buffering"       = "off"

      # Preserve host header
      "nginx.ingress.kubernetes.io/upstream-vhost" = "$host"
    }

    labels = {
      "app.kubernetes.io/name"       = "litellm"
      "app.kubernetes.io/component"  = "ingress"
      "app.kubernetes.io/managed-by" = var.managed_by
    }
  }

  spec {
    ingress_class_name = var.nginx_ingress_class_name

    rule {
      # Match all hosts (ALB handles host routing)
      http {
        path {
          # Capture everything after /litellm/
          # e.g., /litellm/ui -> /ui, /litellm/health -> /health
          path      = "${var.litellm_alb_path_pattern}/(.*)"
          path_type = "ImplementationSpecific"

          backend {
            service {
              name = var.litellm_release_name
              port {
                number = var.litellm_service_port
              }
            }
          }
        }
      }
    }
  }

  depends_on = [helm_release.litellm]
}

# -----------------------------------------------------------------------------
# Ingress to redirect /litellm to /litellm/
# -----------------------------------------------------------------------------
# Without trailing slash, the rewrite-target doesn't work correctly.
# This ingress redirects /litellm -> /litellm/
resource "kubernetes_ingress_v1" "litellm_redirect" {
  count = var.enable_alb_integration && var.use_nginx_ingress ? 1 : 0

  metadata {
    name      = "${var.litellm_release_name}-redirect"
    namespace = var.litellm_namespace

    annotations = {
      "kubernetes.io/ingress.class"                    = var.nginx_ingress_class_name
      "nginx.ingress.kubernetes.io/permanent-redirect" = "https://$host${var.litellm_alb_path_pattern}/"
    }

    labels = {
      "app.kubernetes.io/name"       = "litellm"
      "app.kubernetes.io/component"  = "ingress-redirect"
      "app.kubernetes.io/managed-by" = var.managed_by
    }
  }

  spec {
    ingress_class_name = var.nginx_ingress_class_name

    rule {
      http {
        path {
          # Match exactly /litellm (no trailing slash)
          path      = var.litellm_alb_path_pattern
          path_type = "Exact"

          backend {
            service {
              # This backend is not actually used - redirect happens first
              name = var.litellm_release_name
              port {
                number = var.litellm_service_port
              }
            }
          }
        }
      }
    }
  }

  depends_on = [helm_release.litellm]
}

# =============================================================================
# NGINX Ingress Mode - ALB Listener Rule
# =============================================================================
# When using nginx-ingress, we create our own ALB listener rule that forwards
# to the nginx-ingress target group.
#
# Traffic flow:
#   ALB (/litellm/*) -> nginx-ingress TG -> nginx-ingress -> LiteLLM Ingress -> LiteLLM
# =============================================================================

resource "aws_lb_listener_rule" "litellm_nginx" {
  count = var.enable_alb_integration && var.use_nginx_ingress ? 1 : 0

  listener_arn = local.alb_https_listener_arn
  priority     = var.alb_listener_rule_priority

  action {
    type             = "forward"
    target_group_arn = local.nginx_ingress_target_group_arn
  }

  condition {
    path_pattern {
      values = [var.litellm_alb_path_pattern, "${var.litellm_alb_path_pattern}/*"]
    }
  }

  tags = merge(local.common_tags, {
    Name = "${var.environment_name}-litellm-nginx-rule"
  })

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}
