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

  lifecycle {
    ignore_changes = [
      # Dynatrace OneAgent Operator adds this label dynamically
      metadata[0].labels["dynakube.internal.dynatrace.com/instance"],
    ]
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

  # Disable strict annotation validation (v1.12+ rejects legacy annotations like
  # load-balance: least_conn used by product teams). Required for backward compat.
  set {
    name  = "controller.config.enable-annotation-validation"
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
  port     = var.enable_auto_mode ? 80 : var.node_port_http
  protocol = "HTTP"
  vpc_id   = var.vpc_id

  target_type = var.enable_auto_mode ? "ip" : "instance"

  health_check {
    enabled             = true
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 30
    path                = "/"
    port                = var.enable_auto_mode ? "traffic-port" : tostring(var.node_port_http)
    protocol            = "HTTP"
    matcher             = "404"
  }

  tags = merge(var.tags, {
    Name = "${var.name_prefix}-nginx-tg"
  })

  lifecycle {
    create_before_destroy = true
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

# ASG attachment for instance-based target group (standard mode only)
resource "aws_autoscaling_attachment" "nginx_ingress" {
  count = var.enable_auto_mode ? 0 : 1

  autoscaling_group_name = var.autoscaling_group_name
  lb_target_group_arn    = aws_lb_target_group.nginx_ingress.arn
}

# -----------------------------------------------------------------------------
# TargetGroupBinding for Auto Mode (IP-based target registration)
# Requires AWS Load Balancer Controller to be installed in the cluster.
# The LB Controller watches TargetGroupBinding CRDs and registers pod IPs.
# -----------------------------------------------------------------------------
resource "kubernetes_manifest" "nginx_target_group_binding" {
  count = var.enable_auto_mode ? 1 : 0

  manifest = {
    apiVersion = "elbv2.k8s.aws/v1beta1"
    kind       = "TargetGroupBinding"
    metadata = {
      name      = "nginx-ingress-tgb"
      namespace = var.namespace
    }
    spec = {
      serviceRef = {
        name = "ingress-nginx-controller"
        port = 80
      }
      targetGroupARN = aws_lb_target_group.nginx_ingress.arn
      targetType     = "ip"
    }
  }

  depends_on = [helm_release.nginx_ingress]
}
