# =============================================================================
# Dynatrace Operator + DynKube CR
# =============================================================================
# Deploys Dynatrace Operator and DynKube custom resource for full-stack
# observability: OneAgent (cloudNativeFullStack) + ActiveGate + log monitoring.
# =============================================================================

resource "kubernetes_namespace" "dynatrace" {
  count = var.enable_dynatrace ? 1 : 0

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
  count = var.enable_dynatrace ? 1 : 0

  metadata {
    name      = var.dynakube_name
    namespace = kubernetes_namespace.dynatrace[0].metadata[0].name
  }

  data = {
    apiToken        = var.dynatrace_api_token
    dataIngestToken = var.dynatrace_data_ingest_token
  }
}

# -----------------------------------------------------------------------------
# Dynatrace Operator (Helm)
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
# Wait for CRD registration after operator install
# The operator registers the DynaKube CRD during startup. wait=true on the
# helm_release ensures pods are Ready, but CRD propagation needs a brief buffer.
# -----------------------------------------------------------------------------
resource "time_sleep" "wait_for_dynakube_crd" {
  count           = var.enable_dynatrace ? 1 : 0
  create_duration = "30s"
  depends_on      = [helm_release.dynatrace_operator]
}

# -----------------------------------------------------------------------------
# DynKube Custom Resource (local Helm chart)
# Uses a local chart to avoid kubernetes_manifest CRD validation at plan time.
# -----------------------------------------------------------------------------
resource "helm_release" "dynakube" {
  count = var.enable_dynatrace ? 1 : 0

  name      = var.dynakube_name
  chart     = "${path.module}/charts/dynakube"
  namespace = kubernetes_namespace.dynatrace[0].metadata[0].name
  timeout   = 120

  set {
    name  = "name"
    value = var.dynakube_name
  }

  set {
    name  = "apiUrl"
    value = var.dynatrace_api_url
  }

  set {
    name  = "skipCertCheck"
    value = tostring(var.skip_cert_check)
  }

  set {
    name  = "enableLogMonitoring"
    value = tostring(var.enable_log_monitoring)
  }

  set {
    name  = "enableMetadataEnrichment"
    value = tostring(var.enable_metadata_enrichment)
  }

  set {
    name  = "activeGateCapabilities"
    value = "{${join(",", var.activegate_capabilities)}}"
  }

  set {
    name  = "activeGateResources.requestsCpu"
    value = var.activegate_resources.requests_cpu
  }

  set {
    name  = "activeGateResources.requestsMemory"
    value = var.activegate_resources.requests_memory
  }

  set {
    name  = "activeGateResources.limitsCpu"
    value = var.activegate_resources.limits_cpu
  }

  set {
    name  = "activeGateResources.limitsMemory"
    value = var.activegate_resources.limits_memory
  }

  set {
    name  = "oneAgentTolerations[0].key"
    value = "node-role.kubernetes.io/master"
  }

  set {
    name  = "oneAgentTolerations[0].operator"
    value = "Exists"
  }

  set {
    name  = "oneAgentTolerations[0].effect"
    value = "NoSchedule"
  }

  set {
    name  = "oneAgentTolerations[1].key"
    value = "node-role.kubernetes.io/control-plane"
  }

  set {
    name  = "oneAgentTolerations[1].operator"
    value = "Exists"
  }

  set {
    name  = "oneAgentTolerations[1].effect"
    value = "NoSchedule"
  }

  wait = true

  depends_on = [
    time_sleep.wait_for_dynakube_crd,
    kubernetes_secret.dynakube_tokens
  ]
}
