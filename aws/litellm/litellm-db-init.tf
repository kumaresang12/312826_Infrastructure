# =============================================================================
# LiteLLM Database Initialization Job
# =============================================================================
# Creates a Kubernetes Job that runs once to create the "litellm" database
# in Aurora PostgreSQL. Tables are automatically created by LiteLLM's Prisma
# migrations when the application starts.
# =============================================================================

# =============================================================================
# Database Init Job Secret (Aurora Admin Credentials)
# =============================================================================
resource "kubernetes_secret" "litellm_db_admin_secret" {
  metadata {
    name      = "litellm-db-admin-secret"
    namespace = var.litellm_namespace
    labels = {
      app       = "litellm"
      component = "db-init"
    }
  }

  type = "Opaque"

  data = {
    PGUSER     = data.aws_ssm_parameter.aurora_master_username.value
    PGPASSWORD = data.aws_ssm_parameter.aurora_master_password.value
    PGHOST     = data.aws_ssm_parameter.aurora_endpoint.value
    PGPORT     = data.aws_ssm_parameter.aurora_port.value
  }

  depends_on = [
    kubernetes_namespace.litellm
  ]
}

# =============================================================================
# Database Init Job
# =============================================================================
# Creates the "litellm" database in Aurora if it doesn't exist.
# LiteLLM's Prisma ORM will create all tables automatically on first start.
# Uses kubectl_manifest for stable Job lifecycle (no recreation on completed status).
# =============================================================================
resource "kubectl_manifest" "litellm_db_init_job" {
  yaml_body = templatefile("${path.module}/litellm-db-init-job.yaml", {
    namespace                     = var.litellm_namespace
    db_init_image                 = var.litellm_db_init_image
    db_name                       = var.litellm_database_name
    ttl_seconds_after_finished    = var.litellm_db_init_job_ttl_seconds
    secret_name                   = kubernetes_secret.litellm_db_admin_secret.metadata[0].name
  })

  # CRITICAL: Ignore changes to YAML body to prevent recreation on every apply
  # Job is idempotent (CREATE DATABASE IF NOT EXISTS), safe to keep existing
  lifecycle {
    ignore_changes = [yaml_body]
  }

  depends_on = [
    kubernetes_namespace.litellm,
    kubernetes_secret.litellm_db_admin_secret
  ]
}
