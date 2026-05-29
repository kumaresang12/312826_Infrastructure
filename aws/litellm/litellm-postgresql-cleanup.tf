# =============================================================================
# PostgreSQL StatefulSet Cleanup (Bug Workaround)
# =============================================================================
# PROBLEM: LiteLLM Helm Chart's PostgreSQL subchart ignores
#          postgresql.enabled=false and deploys StatefulSet anyway.
# SOLUTION: Automatically delete the PostgreSQL StatefulSet after deployment
#           when using external database mode.
# =============================================================================

# =============================================================================
# PostgreSQL Cleanup Job Version Trigger
# =============================================================================
# Triggers cleanup job recreation only when Helm release is actually updated
resource "terraform_data" "postgresql_cleanup_trigger" {
  count = local.effective_database_mode == "external" ? 1 : 0

  input = tostring(helm_release.litellm.metadata[0].revision)
}

# =============================================================================
# Kubernetes Job to delete PostgreSQL StatefulSet (runs after Helm release)
# =============================================================================
resource "kubernetes_job" "postgresql_cleanup" {
  # Only create cleanup job when using external database
  count = local.effective_database_mode == "external" ? 1 : 0

  metadata {
    generate_name = "litellm-postgresql-cleanup-"
    namespace     = var.litellm_namespace
    labels = {
      "app.kubernetes.io/name"       = "litellm"
      "app.kubernetes.io/component"  = "postgresql-cleanup"
      "app.kubernetes.io/managed-by" = "terraform"
    }
  }

  spec {
    # Run immediately, don't retry if fails (StatefulSet might not exist)
    backoff_limit = 0
    completions   = 1
    # Clean up Job after 1 hour
    ttl_seconds_after_finished = 3600

    template {
      metadata {
        labels = {
          "app.kubernetes.io/component" = "postgresql-cleanup"
        }
      }
      spec {
        # Use Kubernetes-in-Kubernetes pattern with proper ServiceAccount
        service_account_name = kubernetes_service_account.postgresql_cleanup[0].metadata[0].name
        restart_policy       = "Never"

        container {
          name    = "kubectl"
          image   = "bitnami/kubectl:latest"
          command = ["/bin/sh", "-c"]
          args = [<<-EOT
            echo "=== PostgreSQL Cleanup Job Started ==="
            echo "Waiting 60 seconds for Helm-deployed Jobs to complete..."
            sleep 60
            
            echo "Checking for PostgreSQL StatefulSet created by Helm Chart bug..."
            
            # Delete StatefulSet if it exists
            if kubectl get statefulset litellm-postgresql -n ${var.litellm_namespace} 2>/dev/null; then
              echo "Found PostgreSQL StatefulSet - deleting..."
              kubectl delete statefulset litellm-postgresql -n ${var.litellm_namespace} --ignore-not-found=true --wait=true
              echo "StatefulSet deleted"
            else
              echo "No PostgreSQL StatefulSet found (this is expected with Chart fix)"
            fi
            
            # Delete PVC if it exists
            if kubectl get pvc data-litellm-postgresql-0 -n ${var.litellm_namespace} 2>/dev/null; then
              echo "Found PostgreSQL PVC - deleting..."
              kubectl delete pvc data-litellm-postgresql-0 -n ${var.litellm_namespace} --ignore-not-found=true --wait=true
              echo "PVC deleted"
            else
              echo "No PostgreSQL PVC found"
            fi
            
            echo "=== Cleanup completed successfully ==="
          EOT
          ]
        }
      }
    }
  }

  wait_for_completion = false

  # Recreate cleanup job only when Helm release changes
  lifecycle {
    replace_triggered_by = [terraform_data.postgresql_cleanup_trigger[0].id]
    
    # CRITICAL: Ignore completed job status to prevent recreation every apply
    # kubernetes_job provider sees completed jobs as "drift" and wants to recreate them
    # We ONLY want recreation when Helm release changes (handled by replace_triggered_by)
    ignore_changes = [
      metadata[0].generation,
      metadata[0].resource_version,
      metadata[0].uid
    ]
  }

  # Run cleanup AFTER Helm release completes
  # CRITICAL: Wait for Jobs to complete before cleanup
  # This ensures migrations and provisioning run against Aurora, not PostgreSQL
  depends_on = [helm_release.litellm]
}

# ServiceAccount for cleanup Job (needs permissions to delete StatefulSets/PVCs)
resource "kubernetes_service_account" "postgresql_cleanup" {
  count = local.effective_database_mode == "external" ? 1 : 0

  metadata {
    name      = "litellm-postgresql-cleanup"
    namespace = var.litellm_namespace
  }

  depends_on = [kubernetes_namespace.litellm]
}

# ClusterRole with permissions to delete StatefulSets and PVCs
resource "kubernetes_cluster_role" "postgresql_cleanup" {
  count = local.effective_database_mode == "external" ? 1 : 0

  metadata {
    name = "litellm-postgresql-cleanup"
  }

  rule {
    api_groups = ["apps"]
    resources  = ["statefulsets"]
    verbs      = ["get", "list", "delete"]
  }

  rule {
    api_groups = [""]
    resources  = ["persistentvolumeclaims"]
    verbs      = ["get", "list", "delete"]
  }
}

# ClusterRoleBinding to grant cleanup ServiceAccount the required permissions
resource "kubernetes_cluster_role_binding" "postgresql_cleanup" {
  count = local.effective_database_mode == "external" ? 1 : 0

  metadata {
    name = "litellm-postgresql-cleanup-${var.litellm_namespace}"
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "ClusterRole"
    name      = kubernetes_cluster_role.postgresql_cleanup[0].metadata[0].name
  }

  subject {
    kind      = "ServiceAccount"
    name      = kubernetes_service_account.postgresql_cleanup[0].metadata[0].name
    namespace = var.litellm_namespace
  }
}
