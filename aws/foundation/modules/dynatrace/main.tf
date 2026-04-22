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
# Dynatrace Operator (Helm) — Phase 1
# Installs the operator and registers the DynaKube CRD.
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
# Requires the DynaKube CRD to exist (operator must be deployed first).
# On a new environment, set enable_dynakube = true on the second apply.
# -----------------------------------------------------------------------------
resource "helm_release" "dynakube" {
  count = var.enable_dynatrace && var.enable_dynakube ? 1 : 0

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
    helm_release.dynatrace_operator,
    kubernetes_secret.dynakube_tokens
  ]
}
