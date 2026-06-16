# =============================================================================
# Dynatrace Operator + DynKube CR
# =============================================================================
# Two-phase deployment:
#   Phase 1: enable_dynatrace = true  → deploys operator (registers CRDs)
#   Phase 2: enable_dynakube  = true  → deploys DynKube CR (requires CRDs)
# =============================================================================

resource "kubernetes_namespace" "dynatrace" {
  count = var.enable_dynatrace ? 1 : 0

  metadata {
    name = "dynatrace"
    labels = {
      "app.kubernetes.io/name"       = "dynatrace"
      "app.kubernetes.io/managed-by" = "opentofu"
    }
  }
}

# -----------------------------------------------------------------------------
# Dynatrace Tokens Secret
# -----------------------------------------------------------------------------
resource "kubernetes_secret" "dynakube_tokens" {
  count = var.enable_dynatrace ? 1 : 0

  metadata {
    name      = "${local.name_prefix}-eks"
    namespace = kubernetes_namespace.dynatrace[0].metadata[0].name
  }

  data = {
    apiToken        = var.dynatrace_api_token
    dataIngestToken = var.dynatrace_data_ingest_token
  }
}

# -----------------------------------------------------------------------------
# Dynatrace Operator (Helm) — Phase 1
# -----------------------------------------------------------------------------
resource "helm_release" "dynatrace_operator" {
  count = var.enable_dynatrace ? 1 : 0

  name       = "dynatrace-operator"
  repository = "https://raw.githubusercontent.com/Dynatrace/dynatrace-operator/main/config/helm/repos/stable"
  chart      = "dynatrace-operator"
  version    = var.operator_chart_version
  namespace  = kubernetes_namespace.dynatrace[0].metadata[0].name
  timeout    = 300

  set {
    name  = "installCRD"
    value = "true"
  }

  wait = true
}

# -----------------------------------------------------------------------------
# DynKube Custom Resource (local Helm chart) — Phase 2
# -----------------------------------------------------------------------------
resource "helm_release" "dynakube" {
  count = var.enable_dynatrace && var.enable_dynakube ? 1 : 0

  name      = "${local.name_prefix}-eks"
  chart     = "${path.module}/charts/dynakube"
  namespace = kubernetes_namespace.dynatrace[0].metadata[0].name
  timeout   = 120

  set {
    name  = "name"
    value = "${local.name_prefix}-eks"
  }

  set {
    name  = "apiUrl"
    value = var.dynatrace_api_url
  }

  set {
    name  = "activeGate.requestsCpu"
    value = var.activegate_resources.requests_cpu
  }

  set {
    name  = "activeGate.requestsMemory"
    value = var.activegate_resources.requests_memory
  }

  set {
    name  = "activeGate.limitsCpu"
    value = var.activegate_resources.limits_cpu
  }

  set {
    name  = "activeGate.limitsMemory"
    value = var.activegate_resources.limits_memory
  }

  set {
    name  = "activeGate.replicas"
    value = var.activegate_replicas
  }

  set {
    name  = "enableTelemetryIngest"
    value = tostring(var.enable_telemetry_ingest)
  }

  set {
    name  = "telemetryIngestProtocols"
    value = "{${join(",", var.telemetry_ingest_protocols)}}"
  }

  set {
    name  = "enableOtelCollector"
    value = tostring(var.enable_otel_collector)
  }

  set {
    name  = "otelCollectorImage.repository"
    value = var.otel_collector_image.repository
  }

  set {
    name  = "otelCollectorImage.tag"
    value = var.otel_collector_image.tag
  }

  set {
    name  = "enableLogMonitoring"
    value = tostring(var.enable_log_monitoring)
  }

  set {
    name  = "hostGroup"
    value = var.environment_name
  }

  set {
    name  = "logMonitoringImage.repository"
    value = var.log_monitoring_image.repository
  }

  set {
    name  = "logMonitoringImage.tag"
    value = var.log_monitoring_image.tag
  }

  wait = true

  depends_on = [
    helm_release.dynatrace_operator,
    kubernetes_secret.dynakube_tokens
  ]
}
