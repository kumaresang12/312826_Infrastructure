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
# DynKube Custom Resource
# -----------------------------------------------------------------------------
resource "kubernetes_manifest" "dynakube" {
  count = var.enable_dynatrace ? 1 : 0

  manifest = {
    apiVersion = "dynatrace.com/v1beta6"
    kind       = "DynaKube"
    metadata = {
      name      = var.dynakube_name
      namespace = kubernetes_namespace.dynatrace[0].metadata[0].name
    }
    spec = merge(
      {
        apiUrl        = var.dynatrace_api_url
        skipCertCheck = var.skip_cert_check

        oneAgent = {
          cloudNativeFullStack = {
            tolerations = var.oneagent_tolerations
          }
        }

        activeGate = {
          capabilities = var.activegate_capabilities
          resources = {
            requests = {
              cpu    = var.activegate_resources.requests_cpu
              memory = var.activegate_resources.requests_memory
            }
            limits = {
              cpu    = var.activegate_resources.limits_cpu
              memory = var.activegate_resources.limits_memory
            }
          }
        }

        metadataEnrichment = {
          enabled = var.enable_metadata_enrichment
        }
      },
      var.enable_log_monitoring ? { logMonitoring = {} } : {}
    )
  }

  depends_on = [
    helm_release.dynatrace_operator,
    kubernetes_secret.dynakube_tokens
  ]
}
