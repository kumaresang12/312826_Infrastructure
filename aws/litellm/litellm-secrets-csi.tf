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
        # Each object maps a Secrets Manager secret to a file/alias
        # Use concat of two homogeneous lists to avoid OpenTofu type mismatch
        objects = yamlencode(concat(
          # Secrets WITH jmesPath extraction (JSON secrets)
          [
            for env_var, config in var.litellm_model_secrets : {
              objectName = config.secret_name
              objectType = "secretsmanager"
              jmesPath = [{
                path        = config.secret_key
                objectAlias = env_var
              }]
            }
            if config.secret_key != ""
          ],
          # Secrets WITHOUT jmesPath (whole secret value)
          [
            for env_var, config in var.litellm_model_secrets : {
              objectName  = config.secret_name
              objectType  = "secretsmanager"
              objectAlias = env_var
            }
            if config.secret_key == ""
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
        # Use concat of two homogeneous lists to avoid OpenTofu type mismatch
        objects = yamlencode(concat(
          # Secrets WITH jmesPath extraction (JSON secrets)
          [
            for env_var, config in var.litellm_mcp_secrets : {
              objectName = config.secret_name
              objectType = "secretsmanager"
              jmesPath = [{
                path        = config.secret_key
                objectAlias = env_var
              }]
            }
            if config.secret_key != ""
          ],
          # Secrets WITHOUT jmesPath (whole secret value)
          [
            for env_var, config in var.litellm_mcp_secrets : {
              objectName  = config.secret_name
              objectType  = "secretsmanager"
              objectAlias = env_var
            }
            if config.secret_key == ""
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

  # Helm values for CSI integration (merged unconditionally to avoid type issues)
  # The litellm-helm chart uses:
  # - `volumes` / `volumeMounts` (not extraVolumes/extraVolumeMounts)
  # - `environmentSecrets` (list of secret names, not envFrom)
  csi_helm_values = merge(
    length(local.csi_volumes) > 0 ? { volumes = local.csi_volumes } : {},
    length(local.csi_volume_mounts) > 0 ? { volumeMounts = local.csi_volume_mounts } : {},
    length(local.csi_environment_secrets) > 0 ? { environmentSecrets = local.csi_environment_secrets } : {}
  )
}
