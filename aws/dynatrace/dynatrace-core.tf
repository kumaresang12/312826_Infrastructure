# =============================================================================
# Dynatrace Operator + DynKube CR
# =============================================================================

resource "kubernetes_namespace" "dynatrace" {
  count = var.enable_dynatrace ? 1 : 0

  metadata {
    name = var.dynatrace_namespace
    labels = {
      "app.kubernetes.io/name"       = "dynatrace"
      "app.kubernetes.io/managed-by" = var.managed_by
      "environment"                  = var.environment_name
    }
  }
}

# -----------------------------------------------------------------------------
# Dynatrace Tokens Secret
# -----------------------------------------------------------------------------
resource "kubernetes_secret" "dynakube_tokens" {
  count = var.enable_dynatrace ? 1 : 0

  metadata {
    name      = local.dynakube_name
    namespace = kubernetes_namespace.dynatrace[0].metadata[0].name
  }

  data = {
    apiToken        = var.dynatrace_api_token
    dataIngestToken = var.dynatrace_data_ingest_token
  }
}

# -----------------------------------------------------------------------------
# Dynatrace Operator (Helm)
# Repository: https://raw.githubusercontent.com/Dynatrace/dynatrace-operator/main/config/helm/repos/stable
# OCI alternative: oci://public.ecr.aws/dynatrace/dynatrace-operator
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
# Uses kubectl_manifest to avoid CRD schema validation at plan time.
# kubernetes_manifest would fail on first apply since the CRD is installed
# by the Helm release in the same run.
# -----------------------------------------------------------------------------
resource "kubectl_manifest" "dynakube" {
  count = var.enable_dynatrace ? 1 : 0

  yaml_body = yamlencode({
    apiVersion = "dynatrace.com/v1beta6"
    kind       = "DynaKube"
    metadata = {
      name      = local.dynakube_name
      namespace = kubernetes_namespace.dynatrace[0].metadata[0].name
    }
    spec = merge(
      {
        apiUrl        = var.dynatrace_api_url
        skipCertCheck = var.skip_cert_check

        oneAgent = {
          cloudNativeFullStack = {
            tolerations = [
              for t in var.oneagent_tolerations : {
                key      = t.key
                operator = t.operator
                effect   = t.effect
              }
            ]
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
  })

  depends_on = [
    helm_release.dynatrace_operator,
    kubernetes_secret.dynakube_tokens
  ]
}
