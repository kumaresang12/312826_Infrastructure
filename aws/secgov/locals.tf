# =============================================================================
# Local Values for SecGov
# =============================================================================

locals {
  # SSM Parameter Store prefix
  ssm_prefix = "/${var.environment_name}/riai"

  # EKS / OIDC values from SSM
  eks_cluster_name      = data.aws_ssm_parameter.eks_cluster_name.value
  eks_oidc_provider_arn = data.aws_ssm_parameter.eks_oidc_provider_arn.value
  eks_oidc_provider_url = data.aws_ssm_parameter.eks_oidc_provider_url.value

  # Aurora Configuration (optional SSM override)
  aurora_endpoint = var.enable_audit && var.use_aurora_ssm ? data.aws_ssm_parameter.aurora_endpoint[0].value : var.aurora_endpoint

  # OPA Management PostgreSQL DSN constructed from audit database variables
  # Only construct if password is provided; otherwise let var.opa_mgmt_postgres_dsn override
  opa_mgmt_postgres_dsn_constructed = var.audit_db_password != "" ? "postgresql://${var.audit_db_user}:${var.audit_db_password}@${local.aurora_endpoint}:${var.postgresql_port}/${var.audit_database_name}" : ""

  # Keycloak external URL — always sourced from SSM; used for outputs and SSM writes
  # so downstream consumers receive the stable ingress URL, not a CI tunnel address.
  # Condition covers both tenant setup (tenant_a realm) and secgov realm (riai-sec).
  _keycloak_enabled     = var.enable_tenant_setup || var.enable_secgov_realm
  keycloak_external_url = local._keycloak_enabled ? data.aws_ssm_parameter.keycloak_external_url[0].value : ""
  keycloak_admin_user   = local._keycloak_enabled ? data.aws_ssm_parameter.keycloak_admin_user[0].value : ""

  # URL used by the Keycloak provider and tenant module. In CI/CD the override takes
  # precedence so the runner can reach Keycloak via a kubectl port-forward tunnel.
  keycloak_provider_url = local._keycloak_enabled ? (
    var.keycloak_url_override != "" ? var.keycloak_url_override : data.aws_ssm_parameter.keycloak_external_url[0].value
  ) : ""

  # Base URL used by Keycloak/OPA redirect URL configuration.
  environment_base_url = (var.enable_secgov_realm || var.enable_opa_management) ? data.aws_ssm_parameter.environment_base_url[0].value : ""

  # Common tags for all resources
  common_tags = merge(var.tags, {
    EnvironmentName = var.environment_name
    ClientId        = var.client_id
    Product         = var.product
    Owner           = var.owner
    ManagedBy       = var.managed_by
    Application     = "secgov"
  })

  kafka_topic_definitions = {
    "secgov-audit-events" = {
      topic_name = "secgov.audit.events"
      partitions = var.kafka_topic_partitions.audit_events
    }
    "secgov-decision-audit-events" = {
      topic_name = "secgov.decision.audit.events"
      partitions = var.kafka_topic_partitions.decision_audit_events
    }
    "secgov-otel-logs" = {
      # Must match var.kafka_topic_logs default ("otel-logs") and ADOT receiver topic.
      topic_name = var.kafka_topic_logs
      partitions = var.kafka_topic_partitions.otel_logs
    }
    "secgov-otel-metrics" = {
      # Must match var.kafka_topic_metrics default ("otel-metrics") and ADOT receiver topic.
      topic_name = var.kafka_topic_metrics
      partitions = var.kafka_topic_partitions.otel_metrics
    }
    "secgov-otel-traces" = {
      # Must match var.kafka_topic_traces default ("otel-traces") and ADOT receiver topic.
      topic_name = var.kafka_topic_traces
      partitions = var.kafka_topic_partitions.otel_traces
    }
    # OPA management consumer topics (RIAI-11131)
    "opa-create" = {
      topic_name = "opa_create"
      partitions = var.kafka_topic_partitions.opa_create
    }
    "opa-update" = {
      topic_name = "opa_update"
      partitions = var.kafka_topic_partitions.opa_update
    }
    "opa-delete" = {
      topic_name = "opa_delete"
      partitions = var.kafka_topic_partitions.opa_delete
    }
    "opa-manage-workspace" = {
      topic_name = "opa_manage_workspace"
      partitions = var.kafka_topic_partitions.opa_manage_workspace
    }
    "opa-upsert-workspace" = {
      topic_name = "opa_upsert_workspace"
      partitions = var.kafka_topic_partitions.opa_upsert_workspace
    }
    "opa-upsert-workspace-role" = {
      topic_name = "opa_upsert_workspace_role"
      partitions = var.kafka_topic_partitions.opa_upsert_workspace_role
    }
    "opa-upsert-workspace-action" = {
      topic_name = "opa_upsert_workspace_action"
      partitions = var.kafka_topic_partitions.opa_upsert_workspace_action
    }
    "opa-delete-workspace" = {
      topic_name = "opa_delete_workspace"
      partitions = var.kafka_topic_partitions.opa_delete_workspace
    }
    "opa-delete-workspace-role" = {
      topic_name = "opa_delete_workspace_role"
      partitions = var.kafka_topic_partitions.opa_delete_workspace_role
    }
    "opa-delete-workspace-action" = {
      topic_name = "opa_delete_workspace_action"
      partitions = var.kafka_topic_partitions.opa_delete_workspace_action
    }
  }

  # Consumer groups for ACL configuration
  secgov_consumer_groups = [
    "domain-event-router-group",
    "audit-events-consumer-group",
    "decision-audit-consumer-group",
    "otel-logs-consumer-group",
    "otel-metrics-consumer-group",
    "otel-traces-consumer-group",
    # ADOT Kafka receiver group_ids — must be in ACL list when SASL/ACLs are enabled.
    "adot-otel-logs",
    "adot-otel-metrics",
    "adot-otel-traces"
  ]
}
