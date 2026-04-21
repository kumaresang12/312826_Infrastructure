# =============================================================================
# LiteLLM Database Initialization Job
# =============================================================================
# Creates a Kubernetes Job that runs once to create the "litellm" database
# in Aurora PostgreSQL. Tables are automatically created by LiteLLM's Prisma
# migrations when the application starts.
# =============================================================================

# Only create the job when using external database mode
locals {
  needs_db_init = local.effective_database_mode == "external"
}

# =============================================================================
# Database Init Job Secret (Aurora Admin Credentials)
# =============================================================================
resource "kubectl_manifest" "litellm_db_admin_secret" {
  count = local.needs_db_init ? 1 : 0

  yaml_body = yamlencode({
    apiVersion = "v1"
    kind       = "Secret"
    metadata = {
      name      = "litellm-db-admin-secret"
      namespace = var.litellm_namespace
      labels = {
        app       = "litellm"
        component = "db-init"
      }
    }
    type = "Opaque"
    data = {
      PGUSER     = base64encode(data.aws_ssm_parameter.aurora_master_username[0].value)
      PGPASSWORD = base64encode(data.aws_ssm_parameter.aurora_master_password[0].value)
      PGHOST     = base64encode(data.aws_ssm_parameter.aurora_endpoint[0].value)
      PGPORT     = base64encode(data.aws_ssm_parameter.aurora_port[0].value)
    }
  })

  depends_on = [
    kubernetes_namespace.litellm
  ]
}

# =============================================================================
# Database Init Job
# =============================================================================
# Creates the "litellm" database in Aurora if it doesn't exist.
# LiteLLM's Prisma ORM will create all tables automatically on first start.
# =============================================================================
resource "kubectl_manifest" "litellm_db_init_job" {
  count = local.needs_db_init ? 1 : 0

  yaml_body = yamlencode({
    apiVersion = "batch/v1"
    kind       = "Job"
    metadata = {
      name      = "litellm-db-init"
      namespace = var.litellm_namespace
      labels = {
        app       = "litellm"
        component = "db-init"
      }
    }
    spec = {
      ttlSecondsAfterFinished = var.litellm_db_init_job_ttl_seconds
      backoffLimit            = 3
      template = {
        metadata = {
          labels = {
            app       = "litellm"
            component = "db-init"
          }
        }
        spec = {
          restartPolicy = "OnFailure"
          containers = [{
            name  = "db-create"
            image = var.litellm_db_init_image
            env = [
              {
                name = "PGUSER"
                valueFrom = {
                  secretKeyRef = {
                    name = "litellm-db-admin-secret"
                    key  = "PGUSER"
                  }
                }
              },
              {
                name = "PGPASSWORD"
                valueFrom = {
                  secretKeyRef = {
                    name = "litellm-db-admin-secret"
                    key  = "PGPASSWORD"
                  }
                }
              },
              {
                name = "PGHOST"
                valueFrom = {
                  secretKeyRef = {
                    name = "litellm-db-admin-secret"
                    key  = "PGHOST"
                  }
                }
              },
              {
                name = "PGPORT"
                valueFrom = {
                  secretKeyRef = {
                    name = "litellm-db-admin-secret"
                    key  = "PGPORT"
                  }
                }
              },
              {
                name  = "PGSSLMODE"
                value = "require"
              },
              {
                name  = "LITELLM_DB_NAME"
                value = var.litellm_database_name
              }
            ]
            command = ["/bin/sh", "-c"]
            args = [
              <<-EOT
              set -e
              echo "=========================================="
              echo "LiteLLM Database Initialization"
              echo "=========================================="
              echo "Host: $PGHOST"
              echo "Port: $PGPORT"
              echo "Database: $LITELLM_DB_NAME"
              echo "SSL Mode: $PGSSLMODE"
              echo ""

              # Wait for PostgreSQL to be available
              echo "Waiting for PostgreSQL to be available..."
              MAX_RETRIES=30
              RETRY_COUNT=0
              while [ $RETRY_COUNT -lt $MAX_RETRIES ]; do
                if pg_isready -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" > /dev/null 2>&1; then
                  echo "PostgreSQL is available!"
                  break
                fi
                echo "Waiting for PostgreSQL... ($((RETRY_COUNT + 1))/$MAX_RETRIES)"
                RETRY_COUNT=$((RETRY_COUNT + 1))
                sleep 2
              done

              if [ $RETRY_COUNT -eq $MAX_RETRIES ]; then
                echo "ERROR: PostgreSQL not available after $MAX_RETRIES attempts"
                exit 1
              fi

              # Create the litellm database if it doesn't exist
              echo ""
              echo "Creating database '$LITELLM_DB_NAME' if it doesn't exist..."
              if psql -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d postgres -tc "SELECT 1 FROM pg_database WHERE datname = '$LITELLM_DB_NAME'" | grep -q 1; then
                echo "Database '$LITELLM_DB_NAME' already exists."
              else
                psql -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d postgres -c "CREATE DATABASE $LITELLM_DB_NAME"
                echo "Database '$LITELLM_DB_NAME' created successfully."
              fi

              echo ""
              echo "=========================================="
              echo "Database initialization complete!"
              echo "=========================================="
              echo "LiteLLM's Prisma ORM will create tables automatically on first start."
              EOT
            ]
          }]
        }
      }
    }
  })

  depends_on = [
    kubernetes_namespace.litellm,
    kubectl_manifest.litellm_db_admin_secret
  ]
}

# =============================================================================
# Wait for Job Completion
# =============================================================================
# Waits for the database init job to complete before proceeding with Helm deployment.
# This ensures the database exists before LiteLLM tries to connect.
# =============================================================================
resource "null_resource" "wait_for_litellm_db_init" {
  count = local.needs_db_init ? 1 : 0

  triggers = {
    job_id = kubectl_manifest.litellm_db_init_job[0].id
  }

  provisioner "local-exec" {
    interpreter = ["bash", "-c"]
    command     = <<-EOT
      echo "Waiting for LiteLLM database initialization job to complete..."
      
      MAX_RETRIES=60
      RETRY_INTERVAL=5
      RETRY_COUNT=0
      
      while [ $RETRY_COUNT -lt $MAX_RETRIES ]; do
        # Check job status
        JOB_STATUS=$(kubectl get job litellm-db-init -n ${var.litellm_namespace} -o jsonpath='{.status.succeeded}' 2>/dev/null || echo "")
        
        if [ "$JOB_STATUS" = "1" ]; then
          echo "Database initialization job completed successfully!"
          exit 0
        fi
        
        # Check for failures
        JOB_FAILED=$(kubectl get job litellm-db-init -n ${var.litellm_namespace} -o jsonpath='{.status.failed}' 2>/dev/null || echo "")
        if [ "$JOB_FAILED" != "" ] && [ "$JOB_FAILED" != "0" ]; then
          echo "ERROR: Database initialization job failed!"
          kubectl logs -n ${var.litellm_namespace} -l job-name=litellm-db-init --tail=50
          exit 1
        fi
        
        echo "Job not complete yet, attempt $((RETRY_COUNT + 1))/$MAX_RETRIES"
        RETRY_COUNT=$((RETRY_COUNT + 1))
        sleep $RETRY_INTERVAL
      done
      
      echo "ERROR: Database initialization job did not complete within $((MAX_RETRIES * RETRY_INTERVAL)) seconds"
      exit 1
    EOT
  }

  depends_on = [kubectl_manifest.litellm_db_init_job]
}
