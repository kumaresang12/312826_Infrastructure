# Create the Keycloak namespace
resource "kubernetes_namespace" "keycloak" {
  metadata {
    name = var.keycloak_namespace

    labels = {
      name        = var.keycloak_namespace
      environment = var.environment_name
      managed-by  = "terraform"
    }
  }
}

# Deploy keycloak-config ConfigMap
resource "kubectl_manifest" "keycloak_config" {
  yaml_body = templatefile("${path.module}/keycloak-config/keycloak-config.yaml", {
    namespace       = kubernetes_namespace.keycloak.metadata[0].name
    aurora_endpoint = local.aurora_endpoint
    client_alias    = var.client_alias
    smtp_host       = var.smtp_host
    smtp_port       = var.smtp_port
    smtp_user       = var.smtp_user
  })

  depends_on = [kubernetes_namespace.keycloak]
}

# Deploy keycloak-secret Secret
resource "kubectl_manifest" "keycloak_secret" {
  yaml_body = templatefile("${path.module}/keycloak-config/keycloak-secret.yaml", {
    namespace         = kubernetes_namespace.keycloak.metadata[0].name
    psql_username     = base64encode(var.postgresql_user)
    psql_password     = base64encode(var.postgresql_password)
    keycloak_user     = base64encode(var.keycloak_admin_user)
    keycloak_password = base64encode(var.keycloak_admin_password)
    smtp_password     = base64encode(var.smtp_password)
  })

  depends_on = [kubernetes_namespace.keycloak]
}

# Deploy keycloak-deployment-aurora (full deployment with realm config)
resource "kubectl_manifest" "keycloak_config_realm" {
  yaml_body = templatefile("${path.module}/keycloak-config/keycloak-config-realm.yaml", {
    namespace = kubernetes_namespace.keycloak.metadata[0].name
  })

  depends_on = [
    kubernetes_namespace.keycloak,
    kubectl_manifest.keycloak_config,
    kubectl_manifest.keycloak_secret
  ]
}

# Deploy keycloak-deployment-aurora (full deployment with realm config)
resource "kubectl_manifest" "keycloak_service" {
  yaml_body = templatefile("${path.module}/keycloak-config/keycloak-service.yaml", {
    namespace = kubernetes_namespace.keycloak.metadata[0].name
  })

  depends_on = [
    kubernetes_namespace.keycloak,
    kubectl_manifest.keycloak_config,
    kubectl_manifest.keycloak_secret,
    kubectl_manifest.keycloak_config_realm
  ]
}

# Data source to retrieve the dynamically assigned NodePort
data "kubernetes_service" "keycloak" {
  metadata {
    name      = "keycloak"
    namespace = kubernetes_namespace.keycloak.metadata[0].name
  }

  depends_on = [kubectl_manifest.keycloak_service]
}

# Deploy keycloak-deployment-aurora (full deployment with realm config)
resource "kubectl_manifest" "keycloak_deployment" {
  yaml_body = templatefile("${path.module}/keycloak-config/keycloak-deployment-aurora.yaml", {
    namespace       = kubernetes_namespace.keycloak.metadata[0].name,
    aurora_endpoint = local.aurora_endpoint
  })

  depends_on = [
    kubernetes_namespace.keycloak,
    kubectl_manifest.keycloak_config,
    kubectl_manifest.keycloak_secret,
    kubectl_manifest.keycloak_service,
    kubectl_manifest.keycloak_config_realm
  ]
}

# =============================================================================
# ALB Integration for Keycloak (Optional)
# =============================================================================
# Set enable_alb_integration = false if ALB is not yet deployed.
# This allows Keycloak to be deployed before the ALB infrastructure.

# Target Group for Keycloak NodePort
resource "aws_lb_target_group" "keycloak" {
  count = var.enable_alb_integration ? 1 : 0

  name     = "keycloak-${var.environment_name}-tg"
  port     = data.kubernetes_service.keycloak.spec[0].port[0].node_port
  protocol = "HTTP"
  vpc_id   = local.vpc_id

  target_type = "instance"

  health_check {
    enabled             = true
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = var.keycloak_health_check_timeout
    interval            = var.keycloak_health_check_interval
    path                = var.keycloak_health_check_path
    port                = "traffic-port"
    protocol            = "HTTP"
    matcher             = "200-399"
  }

  tags = merge(local.common_tags, {
    Name = "keycloak-${var.environment_name}-tg"
  })

  lifecycle {
    create_before_destroy = true
  }
}

# ALB Listener Rule for /keycloak path
resource "aws_lb_listener_rule" "keycloak" {
  count = var.enable_alb_integration ? 1 : 0

  listener_arn = local.alb_https_listener_arn
  priority     = var.alb_listener_rule_priority

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.keycloak[0].arn
  }

  condition {
    path_pattern {
      values = ["/keycloak", "/keycloak/*"]
    }
  }

  tags = merge(local.common_tags, {
    Name = "keycloak-${var.environment_name}-rule"
  })
}

# Auto-register EKS nodes to the Keycloak target group
resource "aws_autoscaling_attachment" "keycloak" {
  count = var.enable_alb_integration ? 1 : 0

  autoscaling_group_name = local.autoscaling_group_name
  lb_target_group_arn    = aws_lb_target_group.keycloak[0].arn
}

# =============================================================================
# KEDA ScaledObject for Keycloak
# =============================================================================
resource "kubernetes_manifest" "keycloak_scaledobject" {
  count = var.keda_enabled ? 1 : 0

  manifest = {
    apiVersion = "keda.sh/v1alpha1"
    kind       = "ScaledObject"
    metadata = {
      name      = "keycloak"
      namespace = kubernetes_namespace.keycloak.metadata[0].name
    }
    spec = {
      scaleTargetRef = {
        name = "keycloak"
      }
      minReplicaCount = var.keda_min_replicas
      maxReplicaCount = var.keda_max_replicas
      cooldownPeriod  = var.keda_cooldown_period
      pollingInterval = var.keda_polling_interval
      triggers = [
        {
          type       = "cpu"
          metricType = "Utilization"
          metadata = {
            value = tostring(var.keda_cpu_threshold)
          }
        },
        {
          type       = "memory"
          metricType = "Utilization"
          metadata = {
            value = tostring(var.keda_memory_threshold)
          }
        }
      ]
    }
  }

  depends_on = [kubectl_manifest.keycloak_deployment]
}
