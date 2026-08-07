# =============================================================================
# Talent Acquisition Sub-Module — Aurora Database Infrastructure
# =============================================================================
# This sub-module creates the Talent Acquisition database infrastructure:
# - Kubernetes namespace for Talent Acquisition DB
# - Database initialization job (creates database, user)
# =============================================================================

# =============================================================================
# Alphanumeric First-Character Prefix (default policy)
# =============================================================================
# Guarantees the generated password begins with an alphanumeric character.
# Some downstream consumers (connection string parsers, DB clients, shell
# escape logic) misbehave when a password starts with a special character,
# so the final password is composed as: <1-char alnum prefix> + <23-char body>.
resource "random_string" "talent_acquisition_db_password_prefix" {
  for_each = {
    for k, v in var.talent_acquisition_databases : k => v
    if try(v.db_password, "") == "" && !try(v.url_safe_password, false)
  }

  length  = 1
  special = false
  upper   = true
  lower   = true
  numeric = true
}

# =============================================================================
# Generate Random Password Body for Talent Acquisition DB User (default policy)
# =============================================================================
# Applies to databases where url_safe_password is not enabled. Retains the
# original character set so existing databases and their SSM values are
# unaffected when new URL-safe databases are added.
#
# Length is 23; combined with the 1-character alphanumeric prefix above the
# final password remains 24 characters.
resource "random_password" "talent_acquisition_db_passwords" {
  for_each = {
    for k, v in var.talent_acquisition_databases : k => v
    if try(v.db_password, "") == "" && !try(v.url_safe_password, false)
  }

  length           = 23
  special          = true
  override_special = "!#&*()-_=+[]{}:?"
}

# =============================================================================
# Alphanumeric First-Character Prefix (URL-safe policy)
# =============================================================================
# Same rationale as the default-policy prefix above: forces the first
# character to be alphanumeric. Kept URL-safe (no special characters).
resource "random_string" "talent_acquisition_db_password_prefix_url_safe" {
  for_each = {
    for k, v in var.talent_acquisition_databases : k => v
    if try(v.db_password, "") == "" && try(v.url_safe_password, false)
  }

  length  = 1
  special = false
  upper   = true
  lower   = true
  numeric = true
}

# =============================================================================
# Generate URL-Safe Random Password Body for Talent Acquisition DB User
# =============================================================================
# Applies to databases where url_safe_password = true. Produces alphanumeric
# plus '-' and '_' only, so the resulting password can be embedded in a
# PostgreSQL connection string without URL-encoding.
#
# NOTE: The downstream connection string parser cannot handle characters such
# as '!', '@', '#', '$', '%', '&', '+', '=' (intermittent disconnections), so
# those are deliberately excluded.
#
# Length is 23; combined with the 1-character alphanumeric prefix above the
# final password remains 24 characters.
resource "random_password" "talent_acquisition_db_passwords_url_safe" {
  for_each = {
    for k, v in var.talent_acquisition_databases : k => v
    if try(v.db_password, "") == "" && try(v.url_safe_password, false)
  }

  length           = 23
  special          = true
  override_special = "-_"
  min_upper        = 2
  min_lower        = 2
  min_numeric      = 2
  min_special      = 1
}

locals {
  talent_acquisition_databases_resolved = {
    for k, v in var.talent_acquisition_databases : k => {
      database_name = v.database_name
      db_user       = v.db_user
      db_schema     = v.db_schema
      # Password precedence per entry:
      #   1. explicit db_password from tfvars
      #   2. URL-safe generator when url_safe_password = true
      #   3. default generator otherwise
      # For the generator branches the final value is
      #   <1-char alphanumeric prefix> + <23-char password body>
      # to guarantee the password never starts with a special character.
      db_password = try(v.db_password, "") != "" ? v.db_password : (
        try(v.url_safe_password, false)
        ? "${random_string.talent_acquisition_db_password_prefix_url_safe[k].result}${random_password.talent_acquisition_db_passwords_url_safe[k].result}"
        : "${random_string.talent_acquisition_db_password_prefix[k].result}${random_password.talent_acquisition_db_passwords[k].result}"
      )
      resource_name = replace(k, "_", "-")
      job_name_suffix = substr(sha256(jsonencode({
        database_name = v.database_name
        db_user       = v.db_user
        db_schema     = v.db_schema
        db_password = try(v.db_password, "") != "" ? v.db_password : (
          try(v.url_safe_password, false)
          ? "${random_string.talent_acquisition_db_password_prefix_url_safe[k].result}${random_password.talent_acquisition_db_passwords_url_safe[k].result}"
          : "${random_string.talent_acquisition_db_password_prefix[k].result}${random_password.talent_acquisition_db_passwords[k].result}"
        )
        db_init_image       = var.db_init_image
        ttl_seconds         = var.db_init_job_ttl_seconds
        postgresql_ssl_mode = var.postgresql_ssl_mode
      })), 0, 8)
    }
  }
}

# =============================================================================
# Create the Talent Acquisition DB Namespace
# =============================================================================
resource "kubernetes_namespace" "talent_acquisition_db" {
  metadata {
    name = var.talent_acquisition_db_namespace

    labels = {
      name        = var.talent_acquisition_db_namespace
      environment = var.environment_name
      managed-by  = "terraform"
    }
  }
}

# =============================================================================
# Database Init Script ConfigMap
# =============================================================================
resource "kubectl_manifest" "talent_acquisition_db_init_script" {
  for_each = local.talent_acquisition_databases_resolved

  yaml_body = templatefile("${path.module}/talent-acquisition-config/talent-acquisition-db-init-script.yaml", {
    namespace                       = kubernetes_namespace.talent_acquisition_db.metadata[0].name
    resource_name                   = each.value.resource_name
    database_name                   = each.value.database_name
    talent_acquisition_db_user      = each.value.db_user
    talent_acquisition_db_password  = each.value.db_password
    talent_acquisition_db_schema    = each.value.db_schema
  })

  depends_on = [kubernetes_namespace.talent_acquisition_db]
}

# =============================================================================
# Database Init Job Secret (Admin Credentials)
# =============================================================================
resource "kubectl_manifest" "talent_acquisition_db_admin_secret" {
  yaml_body = templatefile("${path.module}/talent-acquisition-config/talent-acquisition-db-admin-secret.yaml", {
    namespace              = kubernetes_namespace.talent_acquisition_db.metadata[0].name
    postgresql_admin_user  = base64encode(var.postgresql_admin_user)
    postgresql_admin_pass  = base64encode(var.postgresql_admin_password)
    aurora_endpoint        = base64encode(var.aurora_endpoint)
    postgresql_port        = base64encode(tostring(var.postgresql_port))
  })

  depends_on = [kubernetes_namespace.talent_acquisition_db]
}

# =============================================================================
# Database Init Job
# =============================================================================
# This Kubernetes Job:
# 1. Creates the "talent_acquisition" database if it doesn't exist (initContainer)
# 2. Creates the talent_acquisition_user with a unique password (initContainer)
# 3. Grants appropriate permissions to the user (initContainer)
# =============================================================================
resource "kubectl_manifest" "talent_acquisition_db_init_job" {
  for_each = local.talent_acquisition_databases_resolved

  yaml_body = templatefile("${path.module}/talent-acquisition-config/talent-acquisition-db-init-job.yaml", {
    namespace                       = kubernetes_namespace.talent_acquisition_db.metadata[0].name
    resource_name                   = each.value.resource_name
    job_name_suffix                 = each.value.job_name_suffix
    database_name                   = each.value.database_name
    db_init_image                   = var.db_init_image
    ttl_seconds                     = var.db_init_job_ttl_seconds
    postgresql_ssl_mode             = var.postgresql_ssl_mode
    talent_acquisition_db_schema    = each.value.db_schema
  })

  depends_on = [
    kubernetes_namespace.talent_acquisition_db,
    kubectl_manifest.talent_acquisition_db_init_script,
    kubectl_manifest.talent_acquisition_db_admin_secret
  ]
}

# =============================================================================
# Wait for Job Completion
# =============================================================================
resource "null_resource" "wait_for_talent_acquisition_db_init" {
  for_each = local.talent_acquisition_databases_resolved

  triggers = {
    job_id    = kubectl_manifest.talent_acquisition_db_init_job[each.key].id
    job_name  = "talent-acquisition-db-init-${each.value.resource_name}-${each.value.job_name_suffix}"
    namespace = var.talent_acquisition_db_namespace
  }

  provisioner "local-exec" {
    interpreter = ["bash", "-c"]
    command     = <<-EOT
      JOB_NAME="${self.triggers.job_name}"
      NAMESPACE="${self.triggers.namespace}"

      echo "Waiting for Talent Acquisition database initialization job '$JOB_NAME' to complete..."

      MAX_RETRIES=60
      RETRY_INTERVAL=5
      RETRY_COUNT=0
      LAST_POD=""

      capture_logs() {
        # With restartPolicy: Never, each failure is a separate pod that stays
        # in Failed state. Collect logs from every failed pod for the job.
        echo ""
        echo "=== All pods for job $JOB_NAME ==="
        kubectl get pods -n "$NAMESPACE" -l "job-name=$JOB_NAME" \
          -o wide 2>&1 || true

        FAILED_PODS=$(kubectl get pods -n "$NAMESPACE" \
          -l "job-name=$JOB_NAME" \
          --field-selector=status.phase=Failed \
          -o jsonpath='{.items[*].metadata.name}' 2>/dev/null || echo "")

        if [ -z "$FAILED_PODS" ]; then
          echo "(no failed pods found — they may have been cleaned up already)"
          # Fall back to the last known pod name tracked during polling
          if [ -n "$LAST_POD" ]; then
            echo "Attempting logs from last tracked pod: $LAST_POD"
            kubectl logs -n "$NAMESPACE" "$LAST_POD" -c db-setup --tail=100 2>&1 || true
          fi
          return
        fi

        for pod in $FAILED_PODS; do
          echo ""
          echo "=== Pod: $pod ==="
          echo "--- db-setup logs ---"
          kubectl logs -n "$NAMESPACE" "$pod" -c db-setup --tail=100 2>&1 || true
          echo ""
          echo "--- Pod description ---"
          kubectl describe pod -n "$NAMESPACE" "$pod" 2>&1 || true
        done
      }

      while [ $RETRY_COUNT -lt $MAX_RETRIES ]; do
        # Track the most recent pod name on every iteration so we have it
        # available even after Kubernetes deletes the pod on backoffLimit exceeded.
        CURRENT_POD=$(kubectl get pods -n "$NAMESPACE" \
          -l "job-name=$JOB_NAME" \
          -o jsonpath='{.items[-1].metadata.name}' 2>/dev/null || echo "")
        if [ -n "$CURRENT_POD" ]; then
          LAST_POD="$CURRENT_POD"
        fi

        # Check job status
        JOB_STATUS=$(kubectl get job "$JOB_NAME" -n "$NAMESPACE" \
          -o jsonpath='{.status.succeeded}' 2>/dev/null || echo "")

        if [ "$JOB_STATUS" = "1" ]; then
          echo "Database initialization job completed successfully!"
          exit 0
        fi

        # Check for failures
        JOB_FAILED=$(kubectl get job "$JOB_NAME" -n "$NAMESPACE" \
          -o jsonpath='{.status.failed}' 2>/dev/null || echo "")
        if [ "$JOB_FAILED" != "" ] && [ "$JOB_FAILED" != "0" ]; then
          echo "ERROR: Database initialization job '$JOB_NAME' failed (failed pod count: $JOB_FAILED)"
          echo ""
          echo "=== Kubernetes Job status ==="
          kubectl describe job "$JOB_NAME" -n "$NAMESPACE" 2>&1 || true
          echo ""
          echo "=== Container logs ==="
          capture_logs
          echo ""
          echo "=== Recent Warning events in namespace ==="
          kubectl get events -n "$NAMESPACE" \
            --sort-by='.lastTimestamp' --field-selector type=Warning 2>&1 || true
          exit 1
        fi

        echo "Job not complete yet, attempt $((RETRY_COUNT + 1))/$MAX_RETRIES"
        RETRY_COUNT=$((RETRY_COUNT + 1))
        sleep $RETRY_INTERVAL
      done

      echo "ERROR: Database initialization job '$JOB_NAME' did not complete within $((MAX_RETRIES * RETRY_INTERVAL)) seconds"
      echo ""
      echo "=== Final diagnostics ==="
      kubectl describe job "$JOB_NAME" -n "$NAMESPACE" 2>&1 || true
      capture_logs
      exit 1
    EOT
  }

  depends_on = [kubectl_manifest.talent_acquisition_db_init_job]
}

# =============================================================================
# SSM Parameters — Database Credentials (per database)
# =============================================================================
resource "aws_ssm_parameter" "talent_acquisition_db_user" {
  for_each = local.talent_acquisition_databases_resolved

  name        = "${local.ssm_prefix}/talent-acquisition/${each.value.database_name}/db_user"
  type        = "String"
  value       = each.value.db_user
  description = "Database username for Talent Acquisition ${each.value.database_name}"

  tags = local.module_tags

  depends_on = [null_resource.wait_for_talent_acquisition_db_init]
}

resource "aws_ssm_parameter" "talent_acquisition_db_password" {
  for_each = local.talent_acquisition_databases_resolved

  name        = "${local.ssm_prefix}/talent-acquisition/${each.value.database_name}/db_password"
  type        = "SecureString"
  value       = each.value.db_password
  description = "Database password for Talent Acquisition ${each.value.database_name}"

  tags = local.module_tags

  depends_on = [null_resource.wait_for_talent_acquisition_db_init]
}

resource "aws_ssm_parameter" "talent_acquisition_db_name" {
  for_each = local.talent_acquisition_databases_resolved

  name        = "${local.ssm_prefix}/talent-acquisition/${each.value.database_name}/db_name"
  type        = "String"
  value       = each.value.database_name
  description = "Database name for Talent Acquisition ${each.value.database_name}"

  tags = local.module_tags

  depends_on = [null_resource.wait_for_talent_acquisition_db_init]
}
