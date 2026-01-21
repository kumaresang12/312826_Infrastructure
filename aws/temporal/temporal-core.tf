# Create Kubernetes namespace
resource "kubernetes_namespace" "temporal" {
  metadata {
    name = "${var.temporal_namespace}-${var.environment}"
  }
}

# =============================================================================
# RDS CA Certificate for SSL connections
# =============================================================================

# Download RDS CA certificate bundle
data "http" "rds_ca_cert" {
  count = var.postgresql_ssl_enabled ? 1 : 0
  url   = var.rds_ca_cert_url
}

# Create Kubernetes secret with the RDS CA certificate
resource "kubernetes_secret" "rds_ca_cert" {
  count = var.postgresql_ssl_enabled ? 1 : 0

  metadata {
    name      = "rds-ca-cert"
    namespace = kubernetes_namespace.temporal.metadata[0].name
  }

  data = {
    "rds-ca-bundle.pem" = data.http.rds_ca_cert[0].response_body
  }

  type = "Opaque"
}

# Install Temporal using Helm
resource "helm_release" "temporal" {
  name       = var.temporal_release_name
  repository = "https://go.temporal.io/helm-charts"
  chart      = "temporal"
  namespace  = kubernetes_namespace.temporal.metadata[0].name
  timeout    = 900 # 15 minutes

  values = [file("${path.module}/values.postgresql.yaml")]

  set {
    name  = "server.replicaCount"
    value = "1"
  }

  set {
    name  = "elasticsearch.enabled"
    value = "true"
  }

  set {
    name  = "elasticsearch.replicas"
    value = "1"
  }

  set {
    name  = "prometheus.enabled"
    value = "false"
  }

  set {
    name  = "grafana.enabled"
    value = "false"
  }

  set {
    name  = "web.service.type"
    value = "NodePort"
  }

  # Temporal Web authentication configuration
  set {
    name  = "web.additionalEnv[3].name"
    value = "TEMPORAL_AUTH_PROVIDER_URL"
  }

  set {
    name  = "web.additionalEnv[3].value"
    value = var.keycloak_realm_url
  }

  set {
    name  = "web.additionalEnv[4].name"
    value = "TEMPORAL_AUTH_ISSUER_URL"
  }

  set {
    name  = "web.additionalEnv[4].value"
    value = var.keycloak_realm_url
  }

  set {
    name  = "web.additionalEnv[5].name"
    value = "TEMPORAL_AUTH_CLIENT_ID"
  }

  set {
    name  = "web.additionalEnv[5].value"
    value = var.keycloak_client_id
  }

  set {
    name  = "web.additionalEnv[6].name"
    value = "TEMPORAL_AUTH_CALLBACK_URL"
  }

  set {
    name  = "web.additionalEnv[6].value"
    value = "https://${var.domain_name}/auth/sso/callback"
  }

  set {
    name  = "web.additionalEnv[7].name"
    value = "TEMPORAL_AUTH_CLIENT_SECRET"
  }

  set {
    name  = "web.additionalEnv[7].value"
    value = var.keycloak_client_secret
  }

  set {
    name  = "server.config.namespaces.create"
    value = "true"
  }

  set {
    name  = "server.config.namespaces.namespace[0].name"
    value = "default"
  }

  set {
    name  = "server.config.namespaces.namespace[0].retention"
    value = "3d"
  }

  set {
    name  = "server.config.persistence.default.sql.user"
    value = var.postgresql_user
  }

  set {
    name  = "server.config.persistence.default.sql.password"
    value = var.postgresql_password
  }

  set {
    name  = "server.config.persistence.visibility.sql.user"
    value = var.postgresql_user
  }

  set {
    name  = "server.config.persistence.visibility.sql.password"
    value = var.postgresql_password
  }

  set {
    name  = "server.config.persistence.default.sql.host"
    value = var.postgresql_host
  }

  set {
    name  = "server.config.persistence.visibility.sql.host"
    value = var.postgresql_host
  }

  # =============================================================================
  # PostgreSQL SSL/TLS Configuration (for Aurora with force_ssl enabled)
  # =============================================================================

  # Mount RDS CA certificate volume (only when SSL is enabled)
  dynamic "set" {
    for_each = var.postgresql_ssl_enabled ? [1] : []
    content {
      name  = "server.additionalVolumes[0].name"
      value = "rds-ca-cert"
    }
  }

  dynamic "set" {
    for_each = var.postgresql_ssl_enabled ? [1] : []
    content {
      name  = "server.additionalVolumes[0].secret.secretName"
      value = "rds-ca-cert"
    }
  }

  dynamic "set" {
    for_each = var.postgresql_ssl_enabled ? [1] : []
    content {
      name  = "server.additionalVolumeMounts[0].name"
      value = "rds-ca-cert"
    }
  }

  dynamic "set" {
    for_each = var.postgresql_ssl_enabled ? [1] : []
    content {
      name  = "server.additionalVolumeMounts[0].mountPath"
      value = "/etc/ssl/certs/rds"
    }
  }

  dynamic "set" {
    for_each = var.postgresql_ssl_enabled ? [1] : []
    content {
      name  = "server.additionalVolumeMounts[0].readOnly"
      value = "true"
    }
  }

  # TLS configuration for default persistence store
  dynamic "set" {
    for_each = var.postgresql_ssl_enabled ? [1] : []
    content {
      name  = "server.config.persistence.default.sql.tls.enabled"
      value = "true"
    }
  }

  dynamic "set" {
    for_each = var.postgresql_ssl_enabled ? [1] : []
    content {
      name  = "server.config.persistence.default.sql.tls.enableHostVerification"
      value = var.postgresql_ssl_mode == "verify-full" ? "true" : "false"
    }
  }

  dynamic "set" {
    for_each = var.postgresql_ssl_enabled ? [1] : []
    content {
      name  = "server.config.persistence.default.sql.tls.serverName"
      value = var.postgresql_host
    }
  }

  dynamic "set" {
    for_each = var.postgresql_ssl_enabled ? [1] : []
    content {
      name  = "server.config.persistence.default.sql.tls.caFile"
      value = "/etc/ssl/certs/rds/rds-ca-bundle.pem"
    }
  }

  # TLS configuration for visibility persistence store
  dynamic "set" {
    for_each = var.postgresql_ssl_enabled ? [1] : []
    content {
      name  = "server.config.persistence.visibility.sql.tls.enabled"
      value = "true"
    }
  }

  dynamic "set" {
    for_each = var.postgresql_ssl_enabled ? [1] : []
    content {
      name  = "server.config.persistence.visibility.sql.tls.enableHostVerification"
      value = var.postgresql_ssl_mode == "verify-full" ? "true" : "false"
    }
  }

  dynamic "set" {
    for_each = var.postgresql_ssl_enabled ? [1] : []
    content {
      name  = "server.config.persistence.visibility.sql.tls.serverName"
      value = var.postgresql_host
    }
  }

  dynamic "set" {
    for_each = var.postgresql_ssl_enabled ? [1] : []
    content {
      name  = "server.config.persistence.visibility.sql.tls.caFile"
      value = "/etc/ssl/certs/rds/rds-ca-bundle.pem"
    }
  }

  depends_on = [
    kubernetes_namespace.temporal,
    kubernetes_secret.rds_ca_cert
  ]
}

data "kubernetes_service" "temporal_web" {
  metadata {
    name      = "${var.temporal_release_name}-web"
    namespace = kubernetes_namespace.temporal.metadata[0].name
  }

  depends_on = [helm_release.temporal]
}

# =============================================================================
# ALB Integration for Temporal
# =============================================================================

# Target Group for Temporal Web NodePort
resource "aws_lb_target_group" "temporal" {
  name     = "temporal-${var.environment}-web-tg"
  port     = data.kubernetes_service.temporal_web.spec[0].port[0].node_port
  protocol = "HTTP"
  vpc_id   = var.vpc_id
  
  target_type = "instance"

  health_check {
    enabled             = true
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 30
    path                = var.temporal_health_check_path
    port                = "traffic-port"
    protocol            = "HTTP"
    matcher             = "200-399"
  }

  tags = merge(var.tags, {
    Name        = "temporal-${var.environment}-web-tg"
    Environment = var.environment
    ManagedBy   = "terraform"
  })

  lifecycle {
    create_before_destroy = true
  }
}

# ALB Listener Rule for /temporal path
resource "aws_lb_listener_rule" "temporal" {
  listener_arn = var.alb_https_listener_arn
  priority     = var.alb_listener_rule_priority

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.temporal.arn
  }

  condition {
    path_pattern {
      values = ["/temporal", "/temporal/*"]
    }
  }

  tags = merge(var.tags, {
    Name        = "temporal-rule"
    Environment = var.environment
    ManagedBy   = "terraform"
  })
}

# Auto-register EKS nodes to the Temporal target group
resource "aws_autoscaling_attachment" "temporal" {
  autoscaling_group_name = var.autoscaling_group_name
  lb_target_group_arn    = aws_lb_target_group.temporal.arn
}