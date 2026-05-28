# =============================================================================
# Dynatrace Operator + DynKube CR
# =============================================================================
# Two-phase deployment:
#   Phase 1: enable_dynatrace = true  → deploys operator (registers CRDs)
#   Phase 2: enable_dynakube  = true  → deploys DynKube CR (requires CRDs)
#
# On a new environment, run Phase 1 first, then Phase 2 on the next apply.
# After initial setup, both flags stay true for all subsequent applies.
# =============================================================================

resource "kubernetes_namespace" "dynatrace" {

  metadata {
    name = var.namespace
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

  metadata {
    name      = var.dynakube_name
    namespace = kubernetes_namespace.dynatrace.metadata[0].name
  }

  data = {
    apiToken        = var.dynatrace_api_token
    dataIngestToken = var.dynatrace_data_ingest_token
  }
}

# -----------------------------------------------------------------------------
# Dynatrace Operator (Helm) — Phase 1
# Installs the operator and registers the DynaKube CRD.
# -----------------------------------------------------------------------------
resource "helm_release" "dynatrace_operator" {

  name       = "dynatrace-operator"
  repository = "https://raw.githubusercontent.com/Dynatrace/dynatrace-operator/main/config/helm/repos/stable"
  chart      = "dynatrace-operator"
  version    = var.operator_chart_version
  namespace  = kubernetes_namespace.dynatrace.metadata[0].name
  timeout    = 300

  set {
    name  = "installCRD"
    value = "true"
  }

  wait = true
}

# -----------------------------------------------------------------------------
# DynKube Custom Resource (local Helm chart) — Phase 2
# Application monitoring mode with routing/debugging ActiveGate.
# Requires the DynaKube CRD to exist (operator must be deployed first).
# On a new environment, set enable_dynakube = true on the second apply.
# -----------------------------------------------------------------------------
resource "helm_release" "dynakube" {
  count = var.enable_dynakube ? 1 : 0

  name      = var.dynakube_name
  chart     = "${path.module}/charts/dynakube"
  namespace = kubernetes_namespace.dynatrace.metadata[0].name
  timeout   = 120

  set {
    name  = "name"
    value = var.dynakube_name
  }

  set {
    name  = "apiUrl"
    value = var.dynatrace_api_url
  }

  # ActiveGate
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

  # Telemetry Ingest
  set {
    name  = "enableTelemetryIngest"
    value = tostring(var.enable_telemetry_ingest)
  }

  set {
    name  = "telemetryIngestProtocols"
    value = "{${join(",", var.telemetry_ingest_protocols)}}"
  }

  # OTel Collector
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

  # Log Monitoring
  set {
    name  = "enableLogMonitoring"
    value = tostring(var.enable_log_monitoring)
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

# -----------------------------------------------------------------------------
# Namespace Labeling for OneAgent Code Injection (Opt-Out Model)
# -----------------------------------------------------------------------------
# Discovers all cluster namespaces and labels them for Dynatrace injection,
# excluding namespaces in the exclusion list.
# -----------------------------------------------------------------------------

data "kubernetes_all_namespaces" "cluster" {}

locals {
  namespaces_to_label = var.enable_dynakube ? [
    for ns in data.kubernetes_all_namespaces.cluster.namespaces :
    ns if !contains(var.dynatrace_injection_excluded_namespaces, ns)
  ] : []
}

# Use null_resource with kubectl to avoid for_each dependency issues
resource "null_resource" "dynatrace_injection_labels" {
  count = var.enable_dynakube && length(local.namespaces_to_label) > 0 ? 1 : 0

  triggers = {
    namespaces = join(",", local.namespaces_to_label)
  }

  provisioner "local-exec" {
    command = <<-EOT
      for ns in ${join(" ", local.namespaces_to_label)}; do
        kubectl label namespace "$ns" dynatrace.com/inject=true --overwrite || true
      done
    EOT
  }

  depends_on = [data.kubernetes_all_namespaces.cluster]
}