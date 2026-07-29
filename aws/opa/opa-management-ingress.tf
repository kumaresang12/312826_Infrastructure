# =============================================================================
# OPA Management - ALB Ingress Configuration
# =============================================================================
# Creates ALB listener rules that forward /api/opa-management/* and
# /opa-management/* traffic to the
# nginx-ingress target group. nginx-ingress then routes to the appropriate
# K8s Ingress resources (backend API and frontend web).
#
# Traffic flow:
#   ALB (/api/opa-management/*) → nginx-ingress TG → nginx → backend svc
#   ALB (/opa-management/*)     → nginx-ingress TG → nginx → frontend svc
# =============================================================================

# -----------------------------------------------------------------------------
# ALB Listener Rule - Backend API (Priority 140)
# -----------------------------------------------------------------------------
resource "aws_lb_listener_rule" "opa_management_api" {
  count = var.enable_opa_management ? 1 : 0

  listener_arn = local.alb_https_listener_arn
  priority     = var.opa_management_api_priority

  action {
    type             = "forward"
    target_group_arn = local.nginx_ingress_target_group_arn
  }

  condition {
    path_pattern {
      values = ["/api/opa-management", "/api/opa-management/*"]
    }
  }

  tags = merge(local.common_tags, {
    Name = "${var.environment_name}-opa-management-api-rule"
  })
}

# -----------------------------------------------------------------------------
# ALB Listener Rule - Frontend Web (Priority 141)
# -----------------------------------------------------------------------------
resource "aws_lb_listener_rule" "opa_management_web" {
  count = var.enable_opa_management ? 1 : 0

  listener_arn = local.alb_https_listener_arn
  priority     = var.opa_management_web_priority

  action {
    type             = "forward"
    target_group_arn = local.nginx_ingress_target_group_arn
  }

  condition {
    path_pattern {
      values = ["/opa-management/", "/opa-management/*"]
    }
  }

  tags = merge(local.common_tags, {
    Name = "${var.environment_name}-opa-management-web-rule"
  })
}
