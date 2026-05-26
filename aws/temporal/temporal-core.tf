# Create Kubernetes namespace
resource "kubernetes_namespace" "temporal" {
  metadata {
    name = var.temporal_namespace

    labels = {
      name        = var.temporal_namespace
      environment = var.environment_name
      managed-by  = "terraform"
    }
  }

  lifecycle {
    ignore_changes = [
      # Dynatrace OneAgent Operator adds this label dynamically
      metadata[0].labels["dynakube.internal.dynatrace.com/instance"],
    ]
  }
}

# =============================================================================
# RDS CA Certificate for SSL connections
# =============================================================================

# Download RDS CA certificate bundle (only needed for verify-full mode)
data "http" "rds_ca_cert" {
  count = var.postgresql_ssl_enabled && var.postgresql_ssl_mode == "verify-full" ? 1 : 0
  url   = var.rds_ca_cert_url
}

# Create Kubernetes secret with the RDS CA certificate (only needed for verify-full mode)
resource "kubernetes_secret" "rds_ca_cert" {
  count = var.postgresql_ssl_enabled && var.postgresql_ssl_mode == "verify-full" ? 1 : 0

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
  version    = var.temporal_chart_version
  namespace  = kubernetes_namespace.temporal.metadata[0].name
  timeout    = 1200 # 20 minutes - Elasticsearch needs time to initialize before Temporal can start

  # Workaround: Disable wait to prevent Helm from getting stuck in pending-install
  # when all resources are already running. The verification step will check readiness.
  wait = false

  values = [file("${path.module}/values.postgresql.yaml")]

  set {
    name  = "server.replicaCount"
    value = var.temporal_server_replicas
  }

  set {
    name  = "elasticsearch.enabled"
    value = var.elasticsearch_enabled
  }

  set {
    name  = "elasticsearch.replicas"
    value = var.elasticsearch_replicas
  }

  set {
    name  = "prometheus.enabled"
    value = var.prometheus_enabled
  }

  set {
    name  = "grafana.enabled"
    value = var.grafana_enabled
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
    value = local.keycloak_realm_url
  }

  set {
    name  = "web.additionalEnv[4].name"
    value = "TEMPORAL_AUTH_ISSUER_URL"
  }

  set {
    name  = "web.additionalEnv[4].value"
    value = local.keycloak_realm_url
  }

  set {
    name  = "web.additionalEnv[5].name"
    value = "TEMPORAL_AUTH_CLIENT_ID"
  }

  set {
    name  = "web.additionalEnv[5].value"
    value = keycloak_openid_client.temporal.client_id
  }

  set {
    name  = "web.additionalEnv[6].name"
    value = "TEMPORAL_AUTH_CALLBACK_URL"
  }

  set {
    name  = "web.additionalEnv[6].value"
    value = local.temporal_sso_callback_url
  }

  set {
    name  = "web.additionalEnv[7].name"
    value = "TEMPORAL_AUTH_CLIENT_SECRET"
  }

  set {
    name  = "web.additionalEnv[7].value"
    value = keycloak_openid_client.temporal.client_secret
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
    value = var.temporal_default_retention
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
    value = local.aurora_endpoint
  }

  set {
    name  = "server.config.persistence.visibility.sql.host"
    value = local.aurora_endpoint
  }

  # =============================================================================
  # PostgreSQL SSL/TLS Configuration (for Aurora with force_ssl enabled)
  # =============================================================================

  # Mount RDS CA certificate volume (only when SSL is enabled AND using verify-full mode)
  dynamic "set" {
    for_each = var.postgresql_ssl_enabled && var.postgresql_ssl_mode == "verify-full" ? [1] : []
    content {
      name  = "server.additionalVolumes[0].name"
      value = "rds-ca-cert"
    }
  }

  dynamic "set" {
    for_each = var.postgresql_ssl_enabled && var.postgresql_ssl_mode == "verify-full" ? [1] : []
    content {
      name  = "server.additionalVolumes[0].secret.secretName"
      value = "rds-ca-cert"
    }
  }

  dynamic "set" {
    for_each = var.postgresql_ssl_enabled && var.postgresql_ssl_mode == "verify-full" ? [1] : []
    content {
      name  = "server.additionalVolumeMounts[0].name"
      value = "rds-ca-cert"
    }
  }

  dynamic "set" {
    for_each = var.postgresql_ssl_enabled && var.postgresql_ssl_mode == "verify-full" ? [1] : []
    content {
      name  = "server.additionalVolumeMounts[0].mountPath"
      value = "/etc/ssl/certs/rds"
    }
  }

  dynamic "set" {
    for_each = var.postgresql_ssl_enabled && var.postgresql_ssl_mode == "verify-full" ? [1] : []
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
    for_each = var.postgresql_ssl_enabled && var.postgresql_ssl_mode == "verify-full" ? [1] : []
    content {
      name  = "server.config.persistence.default.sql.tls.serverName"
      value = local.aurora_endpoint
    }
  }

  dynamic "set" {
    for_each = var.postgresql_ssl_enabled && var.postgresql_ssl_mode == "verify-full" ? [1] : []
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
    for_each = var.postgresql_ssl_enabled && var.postgresql_ssl_mode == "verify-full" ? [1] : []
    content {
      name  = "server.config.persistence.visibility.sql.tls.serverName"
      value = local.aurora_endpoint
    }
  }

  dynamic "set" {
    for_each = var.postgresql_ssl_enabled && var.postgresql_ssl_mode == "verify-full" ? [1] : []
    content {
      name  = "server.config.persistence.visibility.sql.tls.caFile"
      value = "/etc/ssl/certs/rds/rds-ca-bundle.pem"
    }
  }

  # =============================================================================
  # Resource Configuration - Right-sized per devops-rightsizing-recommendations.md
  # =============================================================================

  # --- Elasticsearch ---
  set {
    name  = "elasticsearch.resources.requests.cpu"
    value = var.elasticsearch_cpu_request
  }
  set {
    name  = "elasticsearch.resources.requests.memory"
    value = var.elasticsearch_memory_request
  }
  set {
    name  = "elasticsearch.resources.limits.cpu"
    value = var.elasticsearch_cpu_limit
  }
  set {
    name  = "elasticsearch.resources.limits.memory"
    value = var.elasticsearch_memory_limit
  }

  # Elasticsearch persistent storage - prevents data loss on node restarts
  set {
    name  = "elasticsearch.persistence.enabled"
    value = "true"
  }
  set {
    name  = "elasticsearch.volumeClaimTemplate.accessModes[0]"
    value = "ReadWriteOnce"
  }
  set {
    name  = "elasticsearch.volumeClaimTemplate.resources.requests.storage"
    value = var.elasticsearch_storage_size
  }

  # --- Temporal History ---
  set {
    name  = "server.history.resources.requests.cpu"
    value = var.temporal_history_cpu_request
  }
  set {
    name  = "server.history.resources.requests.memory"
    value = var.temporal_history_memory_request
  }
  set {
    name  = "server.history.resources.limits.cpu"
    value = var.temporal_history_cpu_limit
  }
  set {
    name  = "server.history.resources.limits.memory"
    value = var.temporal_history_memory_limit
  }

  # --- Temporal Frontend ---
  set {
    name  = "server.frontend.resources.requests.cpu"
    value = var.temporal_frontend_cpu_request
  }
  set {
    name  = "server.frontend.resources.requests.memory"
    value = var.temporal_frontend_memory_request
  }
  set {
    name  = "server.frontend.resources.limits.cpu"
    value = var.temporal_frontend_cpu_limit
  }
  set {
    name  = "server.frontend.resources.limits.memory"
    value = var.temporal_frontend_memory_limit
  }

  # --- Temporal Matching ---
  set {
    name  = "server.matching.resources.requests.cpu"
    value = var.temporal_matching_cpu_request
  }
  set {
    name  = "server.matching.resources.requests.memory"
    value = var.temporal_matching_memory_request
  }
  set {
    name  = "server.matching.resources.limits.cpu"
    value = var.temporal_matching_cpu_limit
  }
  set {
    name  = "server.matching.resources.limits.memory"
    value = var.temporal_matching_memory_limit
  }

  # --- Temporal Worker ---
  set {
    name  = "server.worker.resources.requests.cpu"
    value = var.temporal_worker_cpu_request
  }
  set {
    name  = "server.worker.resources.requests.memory"
    value = var.temporal_worker_memory_request
  }
  set {
    name  = "server.worker.resources.limits.cpu"
    value = var.temporal_worker_cpu_limit
  }
  set {
    name  = "server.worker.resources.limits.memory"
    value = var.temporal_worker_memory_limit
  }

  # --- Temporal Web ---
  set {
    name  = "web.resources.requests.cpu"
    value = var.temporal_web_cpu_request
  }
  set {
    name  = "web.resources.requests.memory"
    value = var.temporal_web_memory_request
  }
  set {
    name  = "web.resources.limits.cpu"
    value = var.temporal_web_cpu_limit
  }
  set {
    name  = "web.resources.limits.memory"
    value = var.temporal_web_memory_limit
  }

  # --- Temporal Admin Tools ---
  set {
    name  = "admintools.resources.requests.cpu"
    value = var.temporal_admintools_cpu_request
  }
  set {
    name  = "admintools.resources.requests.memory"
    value = var.temporal_admintools_memory_request
  }
  set {
    name  = "admintools.resources.limits.cpu"
    value = var.temporal_admintools_cpu_limit
  }
  set {
    name  = "admintools.resources.limits.memory"
    value = var.temporal_admintools_memory_limit
  }

  # Prevent recreation of StatefulSets due to immutable field changes
  # StatefulSets have immutable fields that cannot be changed after creation
  # (e.g., volumeClaimTemplate, serviceName, selector)
  # This lifecycle block prevents Terraform from trying to modify these fields

  lifecycle {
    ignore_changes = [
      # Ignore storage size changes - these must be handled manually via kubectl
      set_list,
      set_sensitive,
      # Ignore version changes that might affect StatefulSet structure
      # Uncomment if you want to prevent automatic chart version updates
      # version,
    ]
  }

  depends_on = [
    kubernetes_namespace.temporal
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
  name     = "temporal-${var.environment_name}-web-tg"
  port     = try(data.kubernetes_service.temporal_web.spec[0].port[0].node_port, 30080)
  protocol = "HTTP"
  vpc_id   = local.vpc_id
  
  target_type = "instance"

  health_check {
    enabled             = true
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = var.temporal_health_check_timeout
    interval            = var.temporal_health_check_interval
    path                = var.temporal_health_check_path
    port                = "traffic-port"
    protocol            = "HTTP"
    matcher             = "200-399"
  }

  tags = merge(local.common_tags, {
    Name = "temporal-${var.environment_name}-web-tg"
  })

  lifecycle {
    create_before_destroy = true
    # Ignore port changes during plan when the data source value is computed
    # The NodePort doesn't change unless the Kubernetes service is recreated
    ignore_changes = [port]
  }
}

# ALB Listener Rule for /temporal path
resource "aws_lb_listener_rule" "temporal" {
  listener_arn = local.alb_https_listener_arn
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

  tags = merge(local.common_tags, {
    Name = "temporal-${var.environment_name}-rule"
  })
}

# Auto-register EKS nodes to the Temporal target group
resource "aws_autoscaling_attachment" "temporal" {
  autoscaling_group_name = local.autoscaling_group_name
  lb_target_group_arn    = aws_lb_target_group.temporal.arn
}