# =============================================================================
# Audit Sub-Module — Database Infrastructure
# =============================================================================
# This sub-module creates the audit database infrastructure:
# - Kubernetes namespace for audit
# - Database initialization job (creates database, user, tables via Flyway)
# =============================================================================

# =============================================================================
# Generate Random Password for Audit DB User (if not provided)
# =============================================================================
resource "random_password" "audit_db_password" {
  count   = var.audit_db_password == "" ? 1 : 0
  length  = 24
  special = true
  # Avoid characters that may cause issues in connection strings
  override_special = "!#$%&*()-_=+[]{}:?"
}

locals {
  # Use provided password or generate one
  audit_db_password = var.audit_db_password != "" ? var.audit_db_password : random_password.audit_db_password[0].result
}

# =============================================================================
# Create the Audit Namespace
# =============================================================================
resource "kubernetes_namespace" "audit" {
  metadata {
    name = var.audit_namespace

    labels = {
      name        = var.audit_namespace
      environment = var.environment_name
      managed-by  = "terraform"
    }
  }
}

# =============================================================================
# Database Init Script ConfigMap
# =============================================================================
resource "kubectl_manifest" "audit_db_init_script" {
  yaml_body = templatefile("${path.module}/audit-config/audit-db-init-script.yaml", {
    namespace         = kubernetes_namespace.audit.metadata[0].name
    database_name     = var.audit_database_name
    audit_db_user     = var.audit_db_user
    audit_db_password = local.audit_db_password
    audit_db_schema   = var.audit_db_schema 
  })

  depends_on = [kubernetes_namespace.audit]
}

# =============================================================================
# Database Flyway Migrations ConfigMap
# =============================================================================
# Dynamically generated from individual SQL files in the sql/ directory.
# To add a new migration, create a new V{N}__{description}.sql file in sql/.
# =============================================================================
resource "kubectl_manifest" "audit_db_flyway_migrations" {
  yaml_body = yamlencode({
    apiVersion = "v1"
    kind       = "ConfigMap"
    metadata = {
      name      = "audit-db-flyway-migrations"
      namespace = kubernetes_namespace.audit.metadata[0].name
      labels = {
        app       = "audit"
        component = "db-migrations"
      }
    }
    data = { for f in fileset("${path.module}/sql", "V*__*.sql") : f => file("${path.module}/sql/${f}") }
  })

  depends_on = [kubernetes_namespace.audit]
}

# =============================================================================
# Database Init Job Secret (Admin Credentials)
# =============================================================================
resource "kubectl_manifest" "audit_db_admin_secret" {
  yaml_body = templatefile("${path.module}/audit-config/audit-db-admin-secret.yaml", {
    namespace              = kubernetes_namespace.audit.metadata[0].name
    postgresql_admin_user  = base64encode(var.postgresql_admin_user)
    postgresql_admin_pass  = base64encode(var.postgresql_admin_password)
    aurora_endpoint        = base64encode(var.aurora_endpoint)
    postgresql_port        = base64encode(tostring(var.postgresql_port))
  })

  depends_on = [kubernetes_namespace.audit]
}

# =============================================================================
# Database Init Job
# =============================================================================
# This Kubernetes Job:
# 1. Creates the "audit" database if it doesn't exist (initContainer)
# 2. Creates the audit_user with a unique password (initContainer)
# 3. Grants appropriate permissions to the user (initContainer)
# 4. Runs Flyway migrations to create/update schema (main container)
# =============================================================================
resource "kubectl_manifest" "audit_db_init_job" {
  yaml_body = templatefile("${path.module}/audit-config/audit-db-init-job.yaml", {
    namespace                = kubernetes_namespace.audit.metadata[0].name
    database_name            = var.audit_database_name
    db_init_image            = var.db_init_image
    flyway_image             = var.flyway_image
    ttl_seconds              = var.db_init_job_ttl_seconds
    postgresql_ssl_mode      = var.postgresql_ssl_mode
    flyway_baseline_version  = var.flyway_baseline_version
    audit_db_schema          = var.audit_db_schema
  })

  # A Kubernetes Job in a terminal state (Succeeded or BackoffLimitExceeded)
  # cannot be restarted by patching it — it must be deleted and recreated.
  # Without this lifecycle rule, adding a new SQL migration file changes the
  # flyway-migrations ConfigMap but leaves the Job resource unchanged, so
  # OpenTofu never destroys the old terminal Job and no new pods are spawned.
  # Replacing the Job whenever the ConfigMap changes guarantees a fresh run.
  lifecycle {
    replace_triggered_by = [kubectl_manifest.audit_db_flyway_migrations]
  }

  depends_on = [
    kubernetes_namespace.audit,
    kubectl_manifest.audit_db_init_script,
    kubectl_manifest.audit_db_flyway_migrations,
    kubectl_manifest.audit_db_admin_secret
  ]
}

# =============================================================================
# Wait for Job Completion
# =============================================================================
resource "null_resource" "wait_for_db_init" {
  triggers = {
    job_id = kubectl_manifest.audit_db_init_job.id
  }

  provisioner "local-exec" {
    interpreter = ["bash", "-c"]
    command     = <<-EOT
      echo "Waiting for audit database initialization job to complete..."

      MAX_RETRIES=60
      RETRY_INTERVAL=5
      RETRY_COUNT=0
      LAST_POD=""

      capture_logs() {
        # With restartPolicy: Never, each failure is a separate pod that stays
        # in Failed state. Collect logs from every failed pod for the job.
        echo ""
        echo "=== All pods for job audit-db-init ==="
        kubectl get pods -n ${var.audit_namespace} -l job-name=audit-db-init \
          -o wide 2>&1 || true

        FAILED_PODS=$(kubectl get pods -n ${var.audit_namespace} \
          -l job-name=audit-db-init \
          --field-selector=status.phase=Failed \
          -o jsonpath='{.items[*].metadata.name}' 2>/dev/null || echo "")

        if [ -z "$FAILED_PODS" ]; then
          echo "(no failed pods found — they may have been cleaned up already)"
          # Fall back to the last known pod name tracked during polling
          if [ -n "$LAST_POD" ]; then
            echo "Attempting logs from last tracked pod: $LAST_POD"
            kubectl logs -n ${var.audit_namespace} "$LAST_POD" -c db-setup --tail=100 2>&1 || true
            kubectl logs -n ${var.audit_namespace} "$LAST_POD" -c flyway-migrate --tail=100 2>&1 || true
          fi
          return
        fi

        for pod in $FAILED_PODS; do
          echo ""
          echo "=== Pod: $pod ==="
          echo "--- db-setup logs ---"
          kubectl logs -n ${var.audit_namespace} "$pod" -c db-setup --tail=100 2>&1 || true
          echo ""
          echo "--- flyway-migrate logs ---"
          kubectl logs -n ${var.audit_namespace} "$pod" -c flyway-migrate --tail=100 2>&1 || true
          echo ""
          echo "--- Pod description ---"
          kubectl describe pod -n ${var.audit_namespace} "$pod" 2>&1 || true
        done
      }

      while [ $RETRY_COUNT -lt $MAX_RETRIES ]; do
        # Track the most recent pod name on every iteration so we have it
        # available even after Kubernetes deletes the pod on backoffLimit exceeded.
        CURRENT_POD=$(kubectl get pods -n ${var.audit_namespace} \
          -l job-name=audit-db-init \
          -o jsonpath='{.items[-1].metadata.name}' 2>/dev/null || echo "")
        if [ -n "$CURRENT_POD" ]; then
          LAST_POD="$CURRENT_POD"
        fi

        # Check job status
        JOB_STATUS=$(kubectl get job audit-db-init -n ${var.audit_namespace} \
          -o jsonpath='{.status.succeeded}' 2>/dev/null || echo "")

        if [ "$JOB_STATUS" = "1" ]; then
          echo "Database initialization job completed successfully!"
          exit 0
        fi

        # Check for failures
        JOB_FAILED=$(kubectl get job audit-db-init -n ${var.audit_namespace} \
          -o jsonpath='{.status.failed}' 2>/dev/null || echo "")
        if [ "$JOB_FAILED" != "" ] && [ "$JOB_FAILED" != "0" ]; then
          echo "ERROR: Database initialization job failed (failed pod count: $JOB_FAILED)"
          echo ""
          echo "=== Kubernetes Job status ==="
          kubectl describe job audit-db-init -n ${var.audit_namespace} 2>&1 || true
          echo ""
          echo "=== Container logs ==="
          capture_logs
          echo ""
          echo "=== Recent Warning events in namespace ==="
          kubectl get events -n ${var.audit_namespace} \
            --sort-by='.lastTimestamp' --field-selector type=Warning 2>&1 || true
          exit 1
        fi

        echo "Job not complete yet, attempt $((RETRY_COUNT + 1))/$MAX_RETRIES"
        RETRY_COUNT=$((RETRY_COUNT + 1))
        sleep $RETRY_INTERVAL
      done

      echo "ERROR: Database initialization job did not complete within $((MAX_RETRIES * RETRY_INTERVAL)) seconds"
      echo ""
      echo "=== Final diagnostics ==="
      kubectl describe job audit-db-init -n ${var.audit_namespace} 2>&1 || true
      capture_logs
      exit 1
    EOT
  }

  depends_on = [kubectl_manifest.audit_db_init_job]
}
