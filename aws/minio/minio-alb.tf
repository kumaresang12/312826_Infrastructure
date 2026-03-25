# =============================================================================
# ALB Integration for MinIO (Optional - Direct Mode)
# =============================================================================
# Creates Target Groups and Listener Rules to expose MinIO via the ALB.
# Set enable_alb_integration = false if ALB is not yet deployed.
#
# IMPORTANT: If use_nginx_ingress = true, this file creates NO resources.
# Traffic will flow through nginx-ingress instead (see minio-ingress.tf).
#
# Direct mode (use_nginx_ingress = false):
#   - Creates NodePort service, Target Groups, Listener Rules
#   - Does NOT support path rewriting (MinIO Console must run at root)
#   - Use this only with a dedicated subdomain for MinIO
#
# Nginx mode (use_nginx_ingress = true):
#   - Uses nginx-ingress for path rewriting
#   - Supports /minio-console/* -> / rewriting
#   - Recommended for sub-path deployments
# =============================================================================

# -----------------------------------------------------------------------------
# NodePort Service for ALB Integration (Direct Mode Only)
# -----------------------------------------------------------------------------
# When ALB integration is enabled WITHOUT nginx, we need to create a NodePort 
# service so the ALB can reach MinIO pods via the node ports.

resource "kubernetes_service" "minio_nodeport" {
  count = var.enable_alb_integration && !var.use_nginx_ingress ? 1 : 0

  metadata {
    name      = "${var.minio_release_name}-nodeport"
    namespace = kubernetes_namespace.minio.metadata[0].name
    labels = {
      "app.kubernetes.io/name"       = "minio"
      "app.kubernetes.io/managed-by" = var.managed_by
    }
  }

  spec {
    type = "NodePort"

    # MinIO Helm chart uses these labels (not the standard kubernetes labels)
    selector = {
      "app"     = "minio"
      "release" = var.minio_release_name
    }

    # MinIO API port
    port {
      name        = "api"
      port        = var.minio_service_port
      target_port = var.minio_service_port
      protocol    = "TCP"
    }

    # MinIO Console port
    port {
      name        = "console"
      port        = var.minio_console_port
      target_port = var.minio_console_port
      protocol    = "TCP"
    }
  }

  depends_on = [helm_release.minio]
}

# Data source to retrieve the dynamically assigned NodePorts
data "kubernetes_service" "minio_nodeport" {
  count = var.enable_alb_integration && !var.use_nginx_ingress ? 1 : 0

  metadata {
    name      = kubernetes_service.minio_nodeport[0].metadata[0].name
    namespace = kubernetes_namespace.minio.metadata[0].name
  }

  depends_on = [kubernetes_service.minio_nodeport]
}

# -----------------------------------------------------------------------------
# Target Group for MinIO Console (Web UI) - Direct Mode Only
# -----------------------------------------------------------------------------
resource "aws_lb_target_group" "minio_console" {
  count = var.enable_alb_integration && !var.use_nginx_ingress ? 1 : 0

  name     = "minio-console-${var.environment_name}-tg"
  port     = data.kubernetes_service.minio_nodeport[0].spec[0].port[1].node_port  # Console port
  protocol = "HTTP"
  vpc_id   = local.vpc_id

  target_type = "instance"

  health_check {
    enabled             = true
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = var.minio_health_check_timeout
    interval            = var.minio_health_check_interval
    path                = var.minio_console_health_check_path
    port                = "traffic-port"
    protocol            = "HTTP"
    matcher             = "200-399"
  }

  tags = merge(local.common_tags, {
    Name = "minio-console-${var.environment_name}-tg"
  })

  lifecycle {
    create_before_destroy = true
  }
}

# -----------------------------------------------------------------------------
# Target Group for MinIO API (S3-compatible) - Direct Mode Only
# -----------------------------------------------------------------------------
resource "aws_lb_target_group" "minio_api" {
  count = var.enable_alb_integration && !var.use_nginx_ingress && var.expose_minio_api ? 1 : 0

  name     = "minio-api-${var.environment_name}-tg"
  port     = data.kubernetes_service.minio_nodeport[0].spec[0].port[0].node_port  # API port
  protocol = "HTTP"
  vpc_id   = local.vpc_id

  target_type = "instance"

  health_check {
    enabled             = true
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = var.minio_health_check_timeout
    interval            = var.minio_health_check_interval
    path                = var.minio_api_health_check_path
    port                = "traffic-port"
    protocol            = "HTTP"
    matcher             = "200-399"
  }

  tags = merge(local.common_tags, {
    Name = "minio-api-${var.environment_name}-tg"
  })

  lifecycle {
    create_before_destroy = true
  }
}

# -----------------------------------------------------------------------------
# ALB Listener Rule for MinIO Console (/minio-console/*) - Direct Mode Only
# -----------------------------------------------------------------------------
resource "aws_lb_listener_rule" "minio_console" {
  count = var.enable_alb_integration && !var.use_nginx_ingress ? 1 : 0

  listener_arn = local.alb_https_listener_arn
  priority     = var.alb_console_listener_rule_priority

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.minio_console[0].arn
  }

  condition {
    path_pattern {
      values = ["/minio-console", "/minio-console/*"]
    }
  }

  tags = merge(local.common_tags, {
    Name = "minio-console-${var.environment_name}-rule"
  })
}

# -----------------------------------------------------------------------------
# ALB Listener Rule for MinIO API (/minio/*) - Direct Mode Only
# -----------------------------------------------------------------------------
resource "aws_lb_listener_rule" "minio_api" {
  count = var.enable_alb_integration && !var.use_nginx_ingress && var.expose_minio_api ? 1 : 0

  listener_arn = local.alb_https_listener_arn
  priority     = var.alb_api_listener_rule_priority

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.minio_api[0].arn
  }

  condition {
    path_pattern {
      values = ["/minio", "/minio/*"]
    }
  }

  tags = merge(local.common_tags, {
    Name = "minio-api-${var.environment_name}-rule"
  })
}

# -----------------------------------------------------------------------------
# Auto-register EKS nodes to the MinIO target groups - Direct Mode Only
# -----------------------------------------------------------------------------
resource "aws_autoscaling_attachment" "minio_console" {
  count = var.enable_alb_integration && !var.use_nginx_ingress ? 1 : 0

  autoscaling_group_name = local.autoscaling_group_name
  lb_target_group_arn    = aws_lb_target_group.minio_console[0].arn
}

resource "aws_autoscaling_attachment" "minio_api" {
  count = var.enable_alb_integration && !var.use_nginx_ingress && var.expose_minio_api ? 1 : 0

  autoscaling_group_name = local.autoscaling_group_name
  lb_target_group_arn    = aws_lb_target_group.minio_api[0].arn
}

# =============================================================================
# NGINX Ingress Mode - ALB Listener Rules
# =============================================================================
# When using nginx-ingress, we create our own ALB listener rules that forward
# to the nginx-ingress target group. This avoids the 5-path-pattern limit on
# the main nginx-ingress listener rule.
#
# Traffic flow:
#   ALB (/minio-console/*) -> nginx-ingress TG -> nginx-ingress -> MinIO Ingress -> MinIO
# =============================================================================

# -----------------------------------------------------------------------------
# ALB Listener Rule for MinIO Console via nginx-ingress
# -----------------------------------------------------------------------------
resource "aws_lb_listener_rule" "minio_console_nginx" {
  count = var.enable_alb_integration && var.use_nginx_ingress ? 1 : 0

  listener_arn = local.alb_https_listener_arn
  priority     = var.alb_console_listener_rule_priority

  action {
    type             = "forward"
    target_group_arn = local.nginx_ingress_target_group_arn
  }

  condition {
    path_pattern {
      values = ["/minio-console", "/minio-console/*"]
    }
  }

  tags = merge(local.common_tags, {
    Name = "minio-console-nginx-${var.environment_name}-rule"
  })
}

# -----------------------------------------------------------------------------
# ALB Listener Rule for MinIO API via nginx-ingress
# -----------------------------------------------------------------------------
resource "aws_lb_listener_rule" "minio_api_nginx" {
  count = var.enable_alb_integration && var.use_nginx_ingress && var.expose_minio_api ? 1 : 0

  listener_arn = local.alb_https_listener_arn
  priority     = var.alb_api_listener_rule_priority

  action {
    type             = "forward"
    target_group_arn = local.nginx_ingress_target_group_arn
  }

  condition {
    path_pattern {
      values = ["/minio", "/minio/*"]
    }
  }

  tags = merge(local.common_tags, {
    Name = "minio-api-nginx-${var.environment_name}-rule"
  })
}

# =============================================================================
# Dedicated Subdomain - Direct ALB Target Group
# =============================================================================
# When enable_minio_api_subdomain is true, create a dedicated NodePort service,
# target group, and host-based ALB listener rule for the MinIO S3 API.
# This bypasses nginx-ingress entirely (like Keycloak) for better performance
# and simpler routing.
#
# Traffic flow:
#   ALB (host: <env>-minio.<domain>) -> MinIO API Target Group -> EKS Node -> MinIO Pod:9000
# =============================================================================

# -----------------------------------------------------------------------------
# NodePort Service for MinIO API Subdomain
# -----------------------------------------------------------------------------
resource "kubernetes_service" "minio_api_subdomain_nodeport" {
  count = var.enable_alb_integration && var.enable_minio_api_subdomain ? 1 : 0

  metadata {
    name      = "${var.minio_release_name}-api-subdomain-np"
    namespace = kubernetes_namespace.minio.metadata[0].name
    labels = {
      "app.kubernetes.io/name"       = "minio"
      "app.kubernetes.io/component"  = "api-subdomain"
      "app.kubernetes.io/managed-by" = var.managed_by
    }
  }

  spec {
    type = "NodePort"

    selector = {
      "app"     = "minio"
      "release" = var.minio_release_name
    }

    port {
      name        = "api"
      port        = var.minio_service_port
      target_port = var.minio_service_port
      protocol    = "TCP"
    }
  }

  depends_on = [helm_release.minio]
}

# Data source to retrieve the dynamically assigned NodePort
data "kubernetes_service" "minio_api_subdomain_nodeport" {
  count = var.enable_alb_integration && var.enable_minio_api_subdomain ? 1 : 0

  metadata {
    name      = kubernetes_service.minio_api_subdomain_nodeport[0].metadata[0].name
    namespace = kubernetes_namespace.minio.metadata[0].name
  }

  depends_on = [kubernetes_service.minio_api_subdomain_nodeport]
}

# -----------------------------------------------------------------------------
# Target Group for MinIO API Subdomain
# -----------------------------------------------------------------------------
resource "aws_lb_target_group" "minio_api_subdomain" {
  count = var.enable_alb_integration && var.enable_minio_api_subdomain ? 1 : 0

  name     = "minio-api-sub-${var.environment_name}-tg"
  port     = data.kubernetes_service.minio_api_subdomain_nodeport[0].spec[0].port[0].node_port
  protocol = "HTTP"
  vpc_id   = local.vpc_id

  target_type = "instance"

  health_check {
    enabled             = true
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = var.minio_health_check_timeout
    interval            = var.minio_health_check_interval
    path                = var.minio_api_health_check_path
    port                = "traffic-port"
    protocol            = "HTTP"
    matcher             = "200-399"
  }

  tags = merge(local.common_tags, {
    Name = "minio-api-sub-${var.environment_name}-tg"
  })

  lifecycle {
    create_before_destroy = true
  }
}

# -----------------------------------------------------------------------------
# ALB Listener Rule for MinIO API Subdomain (host-based)
# -----------------------------------------------------------------------------
resource "aws_lb_listener_rule" "minio_api_subdomain" {
  count = var.enable_alb_integration && var.enable_minio_api_subdomain && var.domain_name != "" ? 1 : 0

  listener_arn = local.alb_https_listener_arn
  priority     = var.alb_api_subdomain_listener_rule_priority

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.minio_api_subdomain[0].arn
  }

  condition {
    host_header {
      values = ["${var.environment_name}-minio.${var.domain_name}"]
    }
  }

  tags = merge(local.common_tags, {
    Name = "minio-api-subdomain-${var.environment_name}-rule"
  })
}

# -----------------------------------------------------------------------------
# Auto-register EKS nodes to the MinIO API Subdomain target group
# -----------------------------------------------------------------------------
resource "aws_autoscaling_attachment" "minio_api_subdomain" {
  count = var.enable_alb_integration && var.enable_minio_api_subdomain ? 1 : 0

  autoscaling_group_name = local.autoscaling_group_name
  lb_target_group_arn    = aws_lb_target_group.minio_api_subdomain[0].arn
}
