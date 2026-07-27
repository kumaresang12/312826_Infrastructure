# =============================================================================
# PostgreSQL StatefulSet Cleanup (Bug Workaround)
# =============================================================================
# PROBLEM: LiteLLM Helm Chart's PostgreSQL subchart ignores
#          postgresql.enabled=false and deploys StatefulSet anyway.
# SOLUTION: Automatically delete the PostgreSQL StatefulSet after deployment
#           when using external database mode.
# =============================================================================

# =============================================================================
# PostgreSQL Cleanup Job
# =============================================================================
# Kubernetes Job to delete PostgreSQL StatefulSet created by Helm Chart bug.
# Uses kubectl_manifest for stable Job lifecycle (no recreation on completed status).
# Runs after Helm release completes to clean up unwanted PostgreSQL resources.
# =============================================================================
resource "kubectl_manifest" "postgresql_cleanup_job" {
  count = local.effective_database_mode == "external" ? 1 : 0

  yaml_body = templatefile("${path.module}/litellm-postgresql-cleanup-job.yaml", {
    namespace            = var.litellm_namespace
    service_account_name = kubernetes_service_account.postgresql_cleanup[0].metadata[0].name
  })

  # CRITICAL: Ignore changes to YAML body to prevent recreation on every apply
  # Cleanup is idempotent (--ignore-not-found), safe to keep existing job
  lifecycle {
    ignore_changes = [yaml_body]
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
    verbs      = ["get", "list", "delete", "watch"]
  }

  rule {
    api_groups = [""]
    resources  = ["persistentvolumeclaims"]
    verbs      = ["get", "list", "delete", "watch"]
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
