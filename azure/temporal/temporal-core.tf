# =============================================================================
# Temporal Core Deployment (Azure / AKS)
# =============================================================================
# Azure equivalent of aws/temporal/temporal-core.tf. Deploys Temporal onto AKS
# via the Temporal Helm chart, backed by Azure Database for PostgreSQL Flexible
# Server. The AWS ALB integration (target group + listener rule + ASG
# attachment) is replaced by a single AGIC Ingress, and the Web service is
# ClusterIP (AGIC routes the Application Gateway to pod IPs) instead of NodePort.
#
# PostgreSQL TLS: Flexible Server enforces require_secure_transport, so the
# Temporal SQL datastores enable TLS in "require" mode (encryption without host
# verification / CA file), mirroring azure/keycloak's sslmode=require. The AWS
# RDS CA-bundle download + verify-full path is dropped.
# =============================================================================

# Create the Temporal namespace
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

# Install Temporal using Helm
resource "helm_release" "temporal" {
  name       = var.temporal_release_name
  repository = "https://go.temporal.io/helm-charts"
  chart      = "temporal"
  version    = var.temporal_chart_version
  namespace  = kubernetes_namespace.temporal.metadata[0].name
  timeout    = 600 # 10 minutes

  values = [file("${path.module}/values.postgresql.yaml")]

  set {
    name  = "server.replicaCount"
    value = var.temporal_server_replicas
  }

  # ClusterIP — AGIC routes the Application Gateway to pod IPs (was NodePort on AWS)
  set {
    name  = "web.service.type"
    value = "ClusterIP"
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

  set_sensitive {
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

  # =============================================================================
  # PostgreSQL connection (Azure Database for PostgreSQL Flexible Server)
  # =============================================================================
  set {
    name  = "server.config.persistence.datastores.default.sql.user"
    value = local.postgres_admin_login
  }

  set_sensitive {
    name  = "server.config.persistence.datastores.default.sql.password"
    value = var.postgresql_password
  }

  set {
    name  = "server.config.persistence.datastores.visibility.sql.user"
    value = local.postgres_admin_login
  }

  set_sensitive {
    name  = "server.config.persistence.datastores.visibility.sql.password"
    value = var.postgresql_password
  }

  set {
    name  = "server.config.persistence.datastores.default.sql.connectAddr"
    value = "${local.aurora_endpoint}:${var.postgresql_port}"
  }

  set {
    name  = "server.config.persistence.datastores.visibility.sql.connectAddr"
    value = "${local.aurora_endpoint}:${var.postgresql_port}"
  }

  # =============================================================================
  # PostgreSQL SSL/TLS Configuration (Flexible Server require_secure_transport)
  # "require" mode: encryption without host verification / CA file.
  # =============================================================================

  # TLS for default persistence store
  dynamic "set" {
    for_each = var.postgresql_ssl_enabled ? [1] : []
    content {
      name  = "server.config.persistence.datastores.default.sql.tls.enabled"
      value = "true"
    }
  }

  dynamic "set" {
    for_each = var.postgresql_ssl_enabled ? [1] : []
    content {
      name  = "server.config.persistence.datastores.default.sql.tls.enableHostVerification"
      value = "false"
    }
  }

  # TLS for visibility persistence store
  dynamic "set" {
    for_each = var.postgresql_ssl_enabled ? [1] : []
    content {
      name  = "server.config.persistence.datastores.visibility.sql.tls.enabled"
      value = "true"
    }
  }

  dynamic "set" {
    for_each = var.postgresql_ssl_enabled ? [1] : []
    content {
      name  = "server.config.persistence.datastores.visibility.sql.tls.enableHostVerification"
      value = "false"
    }
  }

  # =============================================================================
  # Resource Configuration - Right-sized per devops-rightsizing-recommendations.md
  # =============================================================================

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

  depends_on = [
    kubernetes_namespace.temporal
  ]
}

# =============================================================================
# AGIC Ingress (Optional) — replaces the AWS ALB target group + listener rule
# =============================================================================
# Set enable_ingress = false to deploy Temporal before the Application Gateway
# routing is desired (parallels enable_alb_integration on AWS). The Temporal Web
# UI is served under /temporal (TEMPORAL_UI_PUBLIC_PATH in values.postgresql.yaml),
# so the ingress does NOT strip the path prefix.
resource "kubectl_manifest" "temporal_ingress" {
  count = var.enable_ingress ? 1 : 0

  yaml_body = templatefile("${path.module}/temporal-config/temporal-ingress.yaml.tftpl", {
    namespace                            = kubernetes_namespace.temporal.metadata[0].name
    backend_service_name                 = var.enable_backend_https ? local.tls_proxy_name : "${var.temporal_release_name}-web"
    backend_service_port                 = var.enable_backend_https ? 8443 : var.temporal_web_port
    appgw_ssl_cert_name                  = var.appgw_ssl_cert_name
    appgw_rewrite_rule_set_name          = var.appgw_rewrite_rule_set_name
    backend_https                        = var.enable_backend_https
    appgw_backend_trusted_root_cert_name = var.appgw_backend_trusted_root_cert_name
    appgw_backend_hostname               = var.appgw_backend_hostname
  })

  depends_on = [
    helm_release.temporal,
    kubernetes_service.temporal_tls_proxy,
  ]
}
