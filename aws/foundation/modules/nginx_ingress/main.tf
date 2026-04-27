# =============================================================================
# NGINX Ingress Controller Module
# =============================================================================
# Deploys NGINX Ingress Controller via Helm and integrates it with the
# Terraform-managed ALB using a target group + listener rule + ASG attachment.
#
# This provides a single /api/* entry point on the ALB. Individual applications
# define their own Kubernetes Ingress resources to route sub-paths like:
#   /api/security-api/* -> security-api service
#   /api/other-app/*    -> other-app service
#
# The ALB and DNS remain stable — NGINX never creates or destroys load balancers.
# =============================================================================

# -----------------------------------------------------------------------------
# Kubernetes Namespace for NGINX Ingress Controller
# -----------------------------------------------------------------------------
resource "kubernetes_namespace" "nginx_ingress" {
  metadata {
    name = var.namespace

    labels = {
      "app.kubernetes.io/name"       = "ingress-nginx"
      "app.kubernetes.io/managed-by" = "terraform"
    }
  }
}

# -----------------------------------------------------------------------------
# Helm Release - NGINX Ingress Controller
# -----------------------------------------------------------------------------
resource "helm_release" "nginx_ingress" {
  name             = "ingress-nginx"
  repository       = "https://kubernetes.github.io/ingress-nginx"
  chart            = "ingress-nginx"
  version          = var.chart_version
  namespace        = kubernetes_namespace.nginx_ingress.metadata[0].name
  create_namespace = false

  # Expose as NodePort (ALB handles external traffic)
  set {
    name  = "controller.service.type"
    value = "NodePort"
  }

  # Fix the NodePort for HTTP so the target group is stable
  set {
    name  = "controller.service.nodePorts.http"
    value = tostring(var.node_port_http)
  }

  # Fix the NodePort for HTTPS (not used by ALB, but keep deterministic)
  set {
    name  = "controller.service.nodePorts.https"
    value = tostring(var.node_port_https)
  }

  # Ingress class name
  set {
    name  = "controller.ingressClassResource.name"
    value = var.ingress_class_name
  }

  set {
    name  = "controller.ingressClassResource.default"
    value = "false"
  }

  # Use the real client IP from the ALB X-Forwarded-For header
  set {
    name  = "controller.config.use-forwarded-headers"
    value = "true"
  }

  set {
    name  = "controller.config.compute-full-forwarded-for"
    value = "true"
  }

  # Trust the ALB proxy (VPC CIDR)
  set {
    name  = "controller.config.proxy-real-ip-cidr"
    value = var.vpc_cidr
  }

  # Resource requests/limits
  set {
    name  = "controller.resources.requests.cpu"
    value = var.controller_requests_cpu
  }

  set {
    name  = "controller.resources.requests.memory"
    value = var.controller_requests_memory
  }

  set {
    name  = "controller.resources.limits.cpu"
    value = var.controller_limits_cpu
  }

  set {
    name  = "controller.resources.limits.memory"
    value = var.controller_limits_memory
  }

  # Replica count (ignored when HPA is enabled)
  set {
    name  = "controller.replicaCount"
    value = tostring(var.replica_count)
  }

  # HPA configuration
  set {
    name  = "controller.autoscaling.enabled"
    value = tostring(var.hpa_enabled)
  }

  dynamic "set" {
    for_each = var.hpa_enabled ? [1] : []
    content {
      name  = "controller.autoscaling.minReplicas"
      value = tostring(var.hpa_min_replicas)
    }
  }

  dynamic "set" {
    for_each = var.hpa_enabled ? [1] : []
    content {
      name  = "controller.autoscaling.maxReplicas"
      value = tostring(var.hpa_max_replicas)
    }
  }

  dynamic "set" {
    for_each = var.hpa_enabled ? [1] : []
    content {
      name  = "controller.autoscaling.targetCPUUtilizationPercentage"
      value = tostring(var.hpa_target_cpu)
    }
  }

  dynamic "set" {
    for_each = var.hpa_enabled ? [1] : []
    content {
      name  = "controller.autoscaling.targetMemoryUtilizationPercentage"
      value = tostring(var.hpa_target_memory)
    }
  }

  wait            = true
  wait_for_jobs   = true
  timeout         = 600
  atomic          = true
  max_history     = 3
  cleanup_on_fail = true

  depends_on = [kubernetes_namespace.nginx_ingress]
}

# -----------------------------------------------------------------------------
# ALB Target Group - Points to NGINX NodePort
# -----------------------------------------------------------------------------
resource "aws_lb_target_group" "nginx_ingress" {
  name     = "${var.name_prefix}-nginx-tg"
  port     = var.node_port_http
  protocol = "HTTP"
  vpc_id   = var.vpc_id

  target_type = "instance"

  health_check {
    enabled             = true
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 30
    path                = "/"
    port                = tostring(var.node_port_http)
    protocol            = "HTTP"
    matcher             = "404"
  }

  tags = merge(var.tags, {
    Name = "${var.name_prefix}-nginx-tg"
  })

  lifecycle {
    create_before_destroy = true
    # Ignore port changes during plan when the data source value is computed
    # The NodePort doesn't change unless the Kubernetes service is recreated
    ignore_changes = [port]
  }

  depends_on = [helm_release.nginx_ingress]
}

# -----------------------------------------------------------------------------
# ALB Listener Rule - /api/* forwards to NGINX Ingress Controller
# -----------------------------------------------------------------------------
resource "aws_lb_listener_rule" "nginx_ingress" {
  listener_arn = var.alb_https_listener_arn
  priority     = var.alb_listener_rule_priority

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.nginx_ingress.arn
  }

  condition {
    path_pattern {
      values = var.alb_path_patterns
    }
  }

  tags = merge(var.tags, {
    Name = "${var.name_prefix}-nginx-rule"
  })
}

# -----------------------------------------------------------------------------
# ALB Listener Rule - /.well-known/*/riai/marketplace-neumcp* forwards to NGINX
# This ensures only .well-known requests whose path includes a segment starting
# with /riai/marketplace-neumcp are routed to our NGINX target group. Other
# services' .well-known paths (e.g., /.well-known/*/litellm/*) are unaffected.
# -----------------------------------------------------------------------------
resource "aws_lb_listener_rule" "well_known_marketplace" {
  listener_arn = var.alb_https_listener_arn
  priority     = 400

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.nginx_ingress.arn
  }

  condition {
    path_pattern {
      values = ["/.well-known/*/riai/marketplace-neumcp*"]
    }
  }

  tags = merge(var.tags, {
    Name = "${var.name_prefix}-well-known-marketplace"
  })
}

# -----------------------------------------------------------------------------
# Auto-register EKS nodes into the NGINX target group
# -----------------------------------------------------------------------------
resource "aws_autoscaling_attachment" "nginx_ingress" {
  autoscaling_group_name = var.autoscaling_group_name
  lb_target_group_arn    = aws_lb_target_group.nginx_ingress.arn
}
