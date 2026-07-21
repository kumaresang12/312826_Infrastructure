# =============================================================================
# OPA Core Deployment (Azure / AKS)
# =============================================================================
# Azure port of the AWS aws/opa deployment resources. Deploys OPA onto AKS with
# a bundle-sync sidecar that pulls the policy bundle from Azure Blob Storage
# (replacing the AWS S3 + IRSA sidecar). The sidecar authenticates with the
# storage account key mounted from a Kubernetes secret.
# =============================================================================

# Create the OPA namespace
resource "kubernetes_namespace" "opa" {
  metadata {
    name = var.opa_namespace

    labels = {
      name        = var.opa_namespace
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

# Plain service account (no IRSA — the sidecar uses the storage account key).
resource "kubernetes_service_account" "opa_sa" {
  metadata {
    name      = "${lower(var.client_id)}-${var.environment_name}-opa-sa"
    namespace = kubernetes_namespace.opa.metadata[0].name
  }

  depends_on = [kubernetes_namespace.opa]
}

# =============================================================================
# Bearer token (parallels the AWS random_password + SSM SecureString)
# =============================================================================
resource "random_password" "opa_bearer_token" {
  count   = var.opa_bearer_token == "" ? 1 : 0
  length  = 64
  special = false
}

locals {
  opa_bearer_token_value = var.opa_bearer_token != "" ? var.opa_bearer_token : random_password.opa_bearer_token[0].result
}

resource "kubernetes_secret" "opa_credentials" {
  metadata {
    name      = "opa-credentials"
    namespace = kubernetes_namespace.opa.metadata[0].name
  }

  data = {
    bearer_token = local.opa_bearer_token_value
  }

  type = "Opaque"

  depends_on = [kubernetes_namespace.opa]
}

# =============================================================================
# Storage credentials for the bundle-sync sidecar (Azure Blob account key)
# =============================================================================
resource "kubernetes_secret" "opa_storage" {
  metadata {
    name      = "opa-storage"
    namespace = kubernetes_namespace.opa.metadata[0].name
  }

  data = {
    account_name = local.opa_storage_account_name
    account_key  = local.opa_storage_account_key
  }

  type = "Opaque"

  depends_on = [kubernetes_namespace.opa]
}

# =============================================================================
# OPA runtime config ConfigMap (bundle from the local sidecar)
# =============================================================================
resource "kubectl_manifest" "opa_runtime_config" {
  yaml_body = templatefile("${path.module}/opa-config/opa-runtime-config.yaml", {
    namespace   = kubernetes_namespace.opa.metadata[0].name
    bundle_name = var.opa_bundle_name
  })

  depends_on = [kubernetes_namespace.opa]
}

# =============================================================================
# OPA Deployment (OPA server + Azure Blob bundle-sync sidecar)
# =============================================================================
resource "kubectl_manifest" "opa_deployment" {
  yaml_body = templatefile("${path.module}/opa-config/opa-deploy-blob-sidecar.yaml.tftpl", {
    namespace             = kubernetes_namespace.opa.metadata[0].name
    service_account       = kubernetes_service_account.opa_sa.metadata[0].name
    sidecar_image         = var.opa_sidecar_image
    opa_image             = var.opa_image
    storage_secret_name   = kubernetes_secret.opa_storage.metadata[0].name
    bundle_container      = local.opa_storage_container
    bundle_blob           = local.bundle_blob_name
    sync_interval_seconds = var.opa_sync_interval_seconds
    opa_requests_cpu      = var.opa_requests_cpu
    opa_requests_memory   = var.opa_requests_memory
    opa_limits_cpu        = var.opa_limits_cpu
    opa_limits_memory     = var.opa_limits_memory
  })

  wait_for_rollout = false

  depends_on = [
    kubernetes_namespace.opa,
    kubectl_manifest.opa_runtime_config,
    kubernetes_service_account.opa_sa,
    kubernetes_secret.opa_credentials,
    kubernetes_secret.opa_storage,
    azurerm_storage_blob.opa_bundle,
  ]
}

# =============================================================================
# OPA Service (ClusterIP)
# =============================================================================
resource "kubectl_manifest" "opa_service" {
  yaml_body = templatefile("${path.module}/opa-config/opa-svc.yaml", {
    namespace = kubernetes_namespace.opa.metadata[0].name
  })

  depends_on = [
    kubernetes_namespace.opa,
    kubectl_manifest.opa_deployment
  ]
}
