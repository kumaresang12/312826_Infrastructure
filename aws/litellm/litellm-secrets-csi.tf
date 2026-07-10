# =============================================================================
# Secrets Store CSI Driver Integration (ASCP)
# =============================================================================
# Mounts secrets directly from AWS Secrets Manager into pods via the Secrets
# Store CSI Driver. This approach avoids storing secrets in Terraform state
# or Helm release history.
#
# Benefits over the legacy approach (litellm-models.tf):
# - Secrets never appear in Terraform state
# - Secrets never appear in Helm release history
# - Automatic secret rotation without pod restarts (when sync is enabled)
# - Fine-grained access control via IRSA
#
# How it works:
# 1. SecretProviderClass defines which secrets to fetch from Secrets Manager
# 2. CSI driver mounts secrets as files in the pod
# 3. secretObjects syncs to a Kubernetes Secret for env var consumption
# 4. Pod uses envFrom to inject all keys from the K8s Secret
#
# Prerequisites:
# - ASCP EKS add-on installed (Foundation pipeline)
# - IRSA enabled with Secrets Manager read permissions (litellm-irsa.tf)
#
# Docs: https://docs.aws.amazon.com/secretsmanager/latest/userguide/integrating_ascp_irsa.html
# =============================================================================

# -----------------------------------------------------------------------------
# RBAC for CSI Driver Secret Sync
# -----------------------------------------------------------------------------
# The EKS ASCP add-on doesn't include RBAC for secret syncing by default.
# The CSI driver needs cluster-wide permissions to create/update K8s Secrets
# when using secretObjects in SecretProviderClass.
# -----------------------------------------------------------------------------
resource "kubernetes_cluster_role" "csi_driver_secret_sync" {
  count = var.enable_secrets_csi ? 1 : 0

  metadata {
    name = "secrets-store-csi-driver-secret-sync"
    labels = {
      "app.kubernetes.io/name"       = "secrets-store-csi-driver"
      "app.kubernetes.io/component"  = "secret-sync"
      "app.kubernetes.io/managed-by" = "terraform"
    }
  }

  rule {
    api_groups = [""]
    resources  = ["secrets"]
    verbs      = ["get", "list", "watch", "create", "update", "patch", "delete"]
  }
}

resource "kubernetes_cluster_role_binding" "csi_driver_secret_sync" {
  count = var.enable_secrets_csi ? 1 : 0

  metadata {
    name = "secrets-store-csi-driver-secret-sync"
    labels = {
      "app.kubernetes.io/name"       = "secrets-store-csi-driver"
      "app.kubernetes.io/component"  = "secret-sync"
      "app.kubernetes.io/managed-by" = "terraform"
    }
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "ClusterRole"
    name      = kubernetes_cluster_role.csi_driver_secret_sync[0].metadata[0].name
  }

  subject {
    kind      = "ServiceAccount"
    name      = "secrets-store-csi-driver"
    namespace = "aws-secrets-manager"
  }
}

# -----------------------------------------------------------------------------
# Locals for grouping secrets by secret_name (required for ASCP)
# When extracting multiple keys from the same secret, they must be in ONE entry
# with multiple jmesPath items. Duplicate objectName entries cause mount errors.
# -----------------------------------------------------------------------------
locals {
  # Group model secrets by secret_name for jmesPath consolidation
  # Result: { "riai/sandbox/azure-openai" = { "API_KEY" = {...}, "ENDPOINT" = {...} }, ... }
  model_secrets_with_key = {
    for env_var, config in var.litellm_model_secrets :
    env_var => config
    if config.secret_key != ""
  }

  model_secrets_grouped = {
    for secret_name in distinct([for k, v in local.model_secrets_with_key : v.secret_name]) :
    secret_name => {
      for env_var, config in local.model_secrets_with_key :
      env_var => config
      if config.secret_name == secret_name
    }
  }

  # Whole-secret entries (no jmesPath needed)
  model_secrets_whole = {
    for env_var, config in var.litellm_model_secrets :
    env_var => config
    if config.secret_key == ""
  }

  # Same grouping for MCP secrets
  mcp_secrets_with_key = {
    for env_var, config in var.litellm_mcp_secrets :
    env_var => config
    if config.secret_key != ""
  }

  mcp_secrets_grouped = {
    for secret_name in distinct([for k, v in local.mcp_secrets_with_key : v.secret_name]) :
    secret_name => {
      for env_var, config in local.mcp_secrets_with_key :
      env_var => config
      if config.secret_name == secret_name
    }
  }

  mcp_secrets_whole = {
    for env_var, config in var.litellm_mcp_secrets :
    env_var => config
    if config.secret_key == ""
  }
}

# -----------------------------------------------------------------------------
# SecretProviderClass for Model Secrets (API keys, endpoints)
# -----------------------------------------------------------------------------
resource "kubernetes_manifest" "litellm_model_secrets_provider" {
  count = var.enable_secrets_csi && length(var.litellm_model_secrets) > 0 ? 1 : 0

  manifest = {
    apiVersion = "secrets-store.csi.x-k8s.io/v1"
    kind       = "SecretProviderClass"
    metadata = {
      name      = "litellm-model-secrets"
      namespace = var.litellm_namespace
      labels = {
        "app.kubernetes.io/name"       = "litellm"
        "app.kubernetes.io/component"  = "secrets"
        "app.kubernetes.io/managed-by" = "terraform"
      }
    }
    spec = {
      provider = "aws"
      parameters = {
        # JSON array of secret descriptors for the AWS provider
        # Secrets are GROUPED by secret_name - each secret appears ONCE with all jmesPath entries
        objects = yamlencode(concat(
          # Grouped secrets with jmesPath extraction (multiple keys from same secret)
          [
            for secret_name, entries in local.model_secrets_grouped : {
              objectName = secret_name
              objectType = "secretsmanager"
              jmesPath = [
                for env_var, config in entries : {
                  path        = config.secret_key
                  objectAlias = env_var
                }
              ]
            }
          ],
          # Whole-secret entries (no jmesPath, one env var per secret)
          [
            for env_var, config in local.model_secrets_whole : {
              objectName  = config.secret_name
              objectType  = "secretsmanager"
              objectAlias = env_var
            }
          ]
        ))
      }
      # Sync mounted secrets to a Kubernetes Secret for env var injection
      secretObjects = [{
        secretName = "litellm-model-secrets"
        type       = "Opaque"
        labels = {
          "app.kubernetes.io/name"       = "litellm"
          "app.kubernetes.io/component"  = "secrets"
          "app.kubernetes.io/managed-by" = "terraform"
        }
        data = [
          for env_var, config in var.litellm_model_secrets : {
            objectName = env_var
            key        = env_var
          }
        ]
      }]
    }
  }

  depends_on = [kubernetes_namespace.litellm]
}

# -----------------------------------------------------------------------------
# SecretProviderClass for MCP Secrets (API keys for MCP servers)
# -----------------------------------------------------------------------------
resource "kubernetes_manifest" "litellm_mcp_secrets_provider" {
  count = var.enable_secrets_csi && length(var.litellm_mcp_secrets) > 0 ? 1 : 0

  manifest = {
    apiVersion = "secrets-store.csi.x-k8s.io/v1"
    kind       = "SecretProviderClass"
    metadata = {
      name      = "litellm-mcp-secrets"
      namespace = var.litellm_namespace
      labels = {
        "app.kubernetes.io/name"       = "litellm"
        "app.kubernetes.io/component"  = "mcp-secrets"
        "app.kubernetes.io/managed-by" = "terraform"
      }
    }
    spec = {
      provider = "aws"
      parameters = {
        # JSON array of secret descriptors for the AWS provider
        # Secrets are GROUPED by secret_name - each secret appears ONCE with all jmesPath entries
        objects = yamlencode(concat(
          # Grouped secrets with jmesPath extraction (multiple keys from same secret)
          [
            for secret_name, entries in local.mcp_secrets_grouped : {
              objectName = secret_name
              objectType = "secretsmanager"
              jmesPath = [
                for env_var, config in entries : {
                  path        = config.secret_key
                  objectAlias = env_var
                }
              ]
            }
          ],
          # Whole-secret entries (no jmesPath, one env var per secret)
          [
            for env_var, config in local.mcp_secrets_whole : {
              objectName  = config.secret_name
              objectType  = "secretsmanager"
              objectAlias = env_var
            }
          ]
        ))
      }
      secretObjects = [{
        secretName = "litellm-mcp-secrets"
        type       = "Opaque"
        labels = {
          "app.kubernetes.io/name"       = "litellm"
          "app.kubernetes.io/component"  = "mcp-secrets"
          "app.kubernetes.io/managed-by" = "terraform"
        }
        data = [
          for env_var, config in var.litellm_mcp_secrets : {
            objectName = env_var
            key        = env_var
          }
        ]
      }]
    }
  }

  depends_on = [kubernetes_namespace.litellm]
}

# -----------------------------------------------------------------------------
# Placeholder Secrets (required for pod scheduling)
# -----------------------------------------------------------------------------
# The CSI driver creates/updates secrets via secretObjects when the volume is
# mounted. However, Kubernetes validates that referenced secrets exist BEFORE
# scheduling the pod. These placeholder secrets allow the pod to schedule,
# and the CSI driver will populate them with real values on mount.
# -----------------------------------------------------------------------------
resource "kubernetes_secret" "litellm_model_secrets_placeholder" {
  count = var.enable_secrets_csi && length(var.litellm_model_secrets) > 0 ? 1 : 0

  metadata {
    name      = "litellm-model-secrets"
    namespace = var.litellm_namespace
    labels = {
      "app.kubernetes.io/name"       = "litellm"
      "app.kubernetes.io/component"  = "secrets"
      "app.kubernetes.io/managed-by" = "terraform"
    }
    annotations = {
      "secrets-store.csi.x-k8s.io/managed" = "true"
      "description"                        = "Placeholder - populated by CSI driver on mount"
    }
  }

  # Empty data - CSI driver will populate on mount
  data = {}

  lifecycle {
    # CSI driver will update this secret - ignore data changes
    ignore_changes = [data]
  }

  depends_on = [kubernetes_namespace.litellm]
}

resource "kubernetes_secret" "litellm_mcp_secrets_placeholder" {
  count = var.enable_secrets_csi && length(var.litellm_mcp_secrets) > 0 ? 1 : 0

  metadata {
    name      = "litellm-mcp-secrets"
    namespace = var.litellm_namespace
    labels = {
      "app.kubernetes.io/name"       = "litellm"
      "app.kubernetes.io/component"  = "mcp-secrets"
      "app.kubernetes.io/managed-by" = "terraform"
    }
    annotations = {
      "secrets-store.csi.x-k8s.io/managed" = "true"
      "description"                        = "Placeholder - populated by CSI driver on mount"
    }
  }

  # Empty data - CSI driver will populate on mount
  data = {}

  lifecycle {
    # CSI driver will update this secret - ignore data changes
    ignore_changes = [data]
  }

  depends_on = [kubernetes_namespace.litellm]
}

# -----------------------------------------------------------------------------
# Locals for CSI volume configuration
# -----------------------------------------------------------------------------
locals {
  # CSI volumes to mount (one per SecretProviderClass)
  csi_volumes = concat(
    var.enable_secrets_csi && length(var.litellm_model_secrets) > 0 ? [{
      name = "model-secrets"
      csi = {
        driver   = "secrets-store.csi.k8s.io"
        readOnly = true
        volumeAttributes = {
          secretProviderClass = "litellm-model-secrets"
        }
      }
    }] : [],
    var.enable_secrets_csi && length(var.litellm_mcp_secrets) > 0 ? [{
      name = "mcp-secrets"
      csi = {
        driver   = "secrets-store.csi.k8s.io"
        readOnly = true
        volumeAttributes = {
          secretProviderClass = "litellm-mcp-secrets"
        }
      }
    }] : []
  )

  # Volume mounts for the CSI volumes
  csi_volume_mounts = concat(
    var.enable_secrets_csi && length(var.litellm_model_secrets) > 0 ? [{
      name      = "model-secrets"
      mountPath = "/mnt/secrets/model"
      readOnly  = true
    }] : [],
    var.enable_secrets_csi && length(var.litellm_mcp_secrets) > 0 ? [{
      name      = "mcp-secrets"
      mountPath = "/mnt/secrets/mcp"
      readOnly  = true
    }] : []
  )

  # envFrom references to the synced Kubernetes Secrets
  csi_env_from = concat(
    var.enable_secrets_csi && length(var.litellm_model_secrets) > 0 ? [{
      secretRef = {
        name = "litellm-model-secrets"
      }
    }] : [],
    var.enable_secrets_csi && length(var.litellm_mcp_secrets) > 0 ? [{
      secretRef = {
        name = "litellm-mcp-secrets"
      }
    }] : []
  )

  # List of secret names for environmentSecrets (chart-native format)
  csi_environment_secrets = concat(
    var.enable_secrets_csi && length(var.litellm_model_secrets) > 0 ? ["litellm-model-secrets"] : [],
    var.enable_secrets_csi && length(var.litellm_mcp_secrets) > 0 ? ["litellm-mcp-secrets"] : []
  )

  # Reloader annotation to auto-restart pods when secrets change
  # Watches the synced K8s Secrets (updated by CSI driver rotation)
  reloader_annotation = var.enable_secrets_csi ? {
    "secret.reloader.stakater.com/reload" = join(",", local.csi_environment_secrets)
  } : {}

  # Helm values for CSI integration (merged unconditionally to avoid type issues)
  # The litellm-helm chart uses:
  # - `volumes` / `volumeMounts` (not extraVolumes/extraVolumeMounts)
  # - `environmentSecrets` (list of secret names, not envFrom)
  # - `podAnnotations` (for Reloader integration)
  csi_helm_values = merge(
    length(local.csi_volumes) > 0 ? { volumes = local.csi_volumes } : {},
    length(local.csi_volume_mounts) > 0 ? { volumeMounts = local.csi_volume_mounts } : {},
    length(local.csi_environment_secrets) > 0 ? { environmentSecrets = local.csi_environment_secrets } : {},
    length(local.reloader_annotation) > 0 ? { podAnnotations = local.reloader_annotation } : {}
  )
}
