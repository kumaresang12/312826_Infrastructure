# =============================================================================
# TimescaleDB Kubernetes Deployment
# =============================================================================
# Deploys TimescaleDB on EKS using Kubernetes manifests:
# - Namespace
# - ConfigMap (PostgreSQL tuning)
# - Secret (auto-generated credentials)
# - StatefulSet with PVC for persistent storage
# - Service (ClusterIP)
# =============================================================================

# -----------------------------------------------------------------------------
# Random Credentials Generation
# -----------------------------------------------------------------------------
resource "random_password" "timescaledb_password" {
  length           = 24
  special          = true
  override_special = "!#$%&*()-_=+[]{}|:,.<>?"
  min_lower        = 2
  min_upper        = 2
  min_numeric      = 2
  min_special      = 2
}

resource "random_pet" "timescaledb_username" {
  length    = 2
  separator = "_"
  prefix    = "tsdb"
}

# -----------------------------------------------------------------------------
# Kubernetes Namespace
# -----------------------------------------------------------------------------
resource "kubernetes_namespace" "timescaledb" {
  metadata {
    name = var.timescaledb_namespace

    labels = {
      name        = var.timescaledb_namespace
      environment = var.environment_name
      managed-by  = "terraform"
    }
  }
}

# -----------------------------------------------------------------------------
# ConfigMap - PostgreSQL Tuning
# -----------------------------------------------------------------------------
resource "kubectl_manifest" "timescaledb_config" {
  yaml_body = templatefile("${path.module}/timescaledb-config/timescaledb-configmap.yaml", {
    namespace              = kubernetes_namespace.timescaledb.metadata[0].name
    max_connections        = var.timescaledb_max_connections
    shared_buffers         = var.timescaledb_shared_buffers
    work_mem               = var.timescaledb_work_mem
    maintenance_work_mem   = var.timescaledb_maintenance_work_mem
    effective_cache_size   = var.timescaledb_effective_cache_size
  })

  depends_on = [kubernetes_namespace.timescaledb]
}

# -----------------------------------------------------------------------------
# Secret - Database Credentials (auto-generated)
# -----------------------------------------------------------------------------
resource "kubectl_manifest" "timescaledb_secret" {
  yaml_body = templatefile("${path.module}/timescaledb-config/timescaledb-secret.yaml", {
    namespace     = kubernetes_namespace.timescaledb.metadata[0].name
    db_username   = base64encode(random_pet.timescaledb_username.id)
    db_password   = base64encode(random_password.timescaledb_password.result)
    db_name       = base64encode(var.timescaledb_database_name)
  })

  depends_on = [kubernetes_namespace.timescaledb]
}

# -----------------------------------------------------------------------------
# Service - ClusterIP
# -----------------------------------------------------------------------------
resource "kubectl_manifest" "timescaledb_service" {
  yaml_body = templatefile("${path.module}/timescaledb-config/timescaledb-service.yaml", {
    namespace    = kubernetes_namespace.timescaledb.metadata[0].name
    service_port = var.timescaledb_service_port
  })

  depends_on = [kubernetes_namespace.timescaledb]
}

# -----------------------------------------------------------------------------
# PersistentVolumeClaim - Managed independently for data safety
# -----------------------------------------------------------------------------
# The PVC is managed as a standalone resource (not via volumeClaimTemplates)
# so that StatefulSet updates never trigger PVC deletion.
# lifecycle.prevent_destroy prevents accidental data loss on tofu destroy.
# To truly destroy, first remove the lifecycle block, then run destroy.
# -----------------------------------------------------------------------------
resource "kubernetes_persistent_volume_claim" "timescaledb_data" {
  metadata {
    name      = "timescaledb-data"
    namespace = kubernetes_namespace.timescaledb.metadata[0].name

    labels = {
      app        = "timescaledb"
      managed-by = "terraform"
    }
  }

  spec {
    access_modes       = ["ReadWriteOnce"]
    storage_class_name = var.timescaledb_storage_class

    resources {
      requests = {
        storage = var.timescaledb_storage_size
      }
    }
  }

  # Don't wait for Bound state - ebs-gp3-sc uses WaitForFirstConsumer,
  # so the PVC stays Pending until the StatefulSet pod mounts it.
  wait_until_bound = false

  lifecycle {
    # Uncomment to protect data after initial deployment is stable:
    # prevent_destroy = true
  }

  depends_on = [kubernetes_namespace.timescaledb]
}

# -----------------------------------------------------------------------------
# StatefulSet - TimescaleDB with persistent storage
# -----------------------------------------------------------------------------
resource "kubectl_manifest" "timescaledb_statefulset" {
  yaml_body = templatefile("${path.module}/timescaledb-config/timescaledb-statefulset.yaml", {
    namespace      = kubernetes_namespace.timescaledb.metadata[0].name
    image          = var.timescaledb_image
    replicas       = var.timescaledb_replicas
    service_port   = var.timescaledb_service_port
    cpu_request    = var.timescaledb_cpu_request
    cpu_limit      = var.timescaledb_cpu_limit
    memory_request = var.timescaledb_memory_request
    memory_limit   = var.timescaledb_memory_limit
  })

  depends_on = [
    kubernetes_namespace.timescaledb,
    kubectl_manifest.timescaledb_config,
    kubectl_manifest.timescaledb_secret,
    kubectl_manifest.timescaledb_service,
    kubernetes_persistent_volume_claim.timescaledb_data
  ]
}
