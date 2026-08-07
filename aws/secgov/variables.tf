# =============================================================================
# AWS Configuration
# =============================================================================

variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "environment_name" {
  description = "Environment name used for SSM parameter paths (e.g., devops18, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Environment type (sandbox, development, test, performance, production)"
  type        = string
  default     = "sandbox"
}

# =============================================================================
# Tagging Configuration
# =============================================================================

variable "client_id" {
  description = "Client identifier (e.g., devops18, pesb01)"
  type        = string
}

variable "product" {
  description = "Product name for resource tagging"
  type        = string
  default     = "secgov"
}

variable "owner" {
  description = "Owner team for resource tagging"
  type        = string
  default     = "SRE"
}

variable "managed_by" {
  description = "Team managing this infrastructure"
  type        = string
  default     = "SRE IAC DevOps"
}

variable "tags" {
  description = "Additional tags to apply to resources (merged with common_tags)"
  type        = map(string)
  default     = {}
}

# =============================================================================
# Feature Flags
# =============================================================================

variable "enable_s3" {
  description = "Enable S3 bucket + IRSA sub-module"
  type        = bool
  default     = true
}

variable "enable_audit" {
  description = "Enable audit database infrastructure sub-module"
  type        = bool
  default     = true
}

variable "enable_otel_monitoring" {
  description = "Enable OTel monitoring sub-module (ADOT Collector + CloudWatch alarms, dashboard, log groups, and metric filters for the audit consumer pipeline)"
  type        = bool
  default     = false
}

variable "enable_tenant_setup" {
  description = "Enable creation of the tenant_a Keycloak realm, 4 OIDC clients, 6 test users, client roles, and OBO scope mappings on the existing Keycloak instance in the cluster. Requires the Keycloak pipeline to have been applied first so the external URL is in SSM. Set true for sandbox (devops17) and development (dev01)."
  type        = bool
  default     = false
}

variable "enable_secgov_realm" {
  description = "Enable provisioning of the sec-gov-control-plane-backend-core OIDC client, three client roles (tenant-admin, audit-viewer, security-admin), and four realm groups within the existing riai-sec Keycloak realm. Requires the Keycloak pipeline to have been applied first so the external URL is in SSM. Set true for sandbox and development. See RIAI-2794."
  type        = bool
  default     = false
}

# =============================================================================
# Keycloak Tenant Configuration (used when enable_tenant_setup = true)
# =============================================================================

variable "keycloak_admin_user" {
  description = "Keycloak admin username (used to configure the keycloak provider and OBO scope-mapping calls)"
  type        = string
  default     = "admin"
}

variable "keycloak_url_override" {
  description = "Override the Keycloak URL read from SSM. When set, the Keycloak provider and tenant module use this URL instead of the SSM external_url. Pass via TF_VAR_keycloak_url_override. Used in CI/CD to point at a kubectl port-forward tunnel (e.g., http://localhost:8080) so the runner does not need direct network access to the Keycloak ingress."
  type        = string
  default     = ""
}

variable "keycloak_admin_password" {
  description = "Keycloak admin password. Pass via TF_VAR_keycloak_admin_password or the workflow secret. Required when enable_tenant_setup = true."
  type        = string
  sensitive   = true
  default     = ""

  validation {
    condition     = !var.enable_tenant_setup || trimspace(var.keycloak_admin_password) != ""
    error_message = "keycloak_admin_password must be set to a non-empty value when enable_tenant_setup is true."
  }

  validation {
    condition     = !var.enable_secgov_realm || trimspace(var.keycloak_admin_password) != ""
    error_message = "keycloak_admin_password must be provided when enable_secgov_realm is true."
  }
}

variable "tenant_realm_name" {
  description = "Name of the Keycloak realm to create for tenant testing"
  type        = string
  default     = "tenant_a"
}

variable "tenant_region" {
  description = "AWS region value injected as a hardcoded 'region' claim in web client tokens"
  type        = string
  default     = ""
}

variable "tenant_users_password" {
  description = "Password assigned to all six test users. Pass via TF_VAR_tenant_users_password or the workflow secret."
  type        = string
  sensitive   = true
  default     = ""

  validation {
    condition     = !var.enable_tenant_setup || trimspace(var.tenant_users_password) != ""
    error_message = "tenant_users_password must be set to a non-empty value when enable_tenant_setup is true."
  }
}

variable "tenant_marketplace_backend_core_client_id" {
  description = "Client ID for the Marketplace Backend Core OIDC client"
  type        = string
  default     = "marketplace-backend-core"
}

# =============================================================================
# Rate Limiting Configuration (Nginx)
# =============================================================================
# GENERAL_ prefixed rate limiting parameters applied by default to all services.
# Can be overridden per-service in future implementations.
# Used by the Security API and Control Plane API containers to configure nginx
# rate limiting via environment variables and envsubst.

variable "general_rate_limit_per_minute" {
  description = "General rate limit: maximum requests per minute per IP address (GENERAL_RATE_LIMIT_PER_MINUTE)"
  type        = string
  default     = "60"
}

variable "general_rate_limit_per_hour" {
  description = "General rate limit: maximum requests per hour per IP address (GENERAL_RATE_LIMIT_PER_HOUR)"
  type        = string
  default     = "1000"
}

variable "general_rate_limit_burst_per_minute" {
  description = "General rate limit: burst allowance above per-minute limit (GENERAL_RATE_LIMIT_BURST_PER_MINUTE)"
  type        = string
  default     = "20"
}

variable "general_rate_limit_burst_per_hour" {
  description = "General rate limit: burst allowance above per-hour limit (GENERAL_RATE_LIMIT_BURST_PER_HOUR)"
  type        = string
  default     = "100"
}

variable "tenant_marketplace_web_core_client_id" {
  description = "Client ID for the Marketplace Web Core OIDC client"
  type        = string
  default     = "marketplace-web-core"
}

variable "tenant_canvas_backend_core_client_id" {
  description = "Client ID for the Canvas Backend Core OIDC client"
  type        = string
  default     = "canvas-backend-core"
}

variable "tenant_canvas_web_core_client_id" {
  description = "Client ID for the Canvas Web Core OIDC client"
  type        = string
  default     = "canvas-web-core"
}

# =============================================================================
# SecGov Keycloak Realm Configuration (used when enable_secgov_realm = true)
# =============================================================================

variable "secgov_realm_name" {
  description = "Name of the existing Keycloak realm to extend with SecGov resources (riai-sec). The realm must already exist — it is not created by this module."
  type        = string
  default     = "riai-sec"
}

variable "secgov_backend_core_client_id" {
  description = "Client ID for the SecGov Control Plane Backend Core OIDC client"
  type        = string
  default     = "sec-gov-control-plane-backend-core"
}

# =============================================================================
# SecGov / Evidence API Configuration
# =============================================================================

variable "secgov_namespace" {
  description = "Kubernetes namespace for the Evidence API"
  type        = string
  default     = "security-api"
}

variable "secgov_service_account_name" {
  description = "Kubernetes ServiceAccount name for Evidence API"
  type        = string
  default     = "evidence-api-sa"
}

variable "create_namespace" {
  description = "Whether to create the Kubernetes namespace for SecGov. Set to false if it already exists."
  type        = bool
  default     = true
}

# =============================================================================
# Kafka Configuration
# =============================================================================

variable "enable_kafka_topics" {
  description = "Enable provisioning of SecGov Kafka topics and credentials"
  type        = bool
  default     = true
}

variable "enable_kafka_user" {
  description = "Enable creation of Kafka user with SASL authentication. Set to false for PLAINTEXT connections."
  type        = bool
  default     = false
}

variable "kafka_sasl_username" {
  description = "SASL username for SecGov Kafka access"
  type        = string
  default     = "secgov-app"
}

variable "kafka_namespace" {
  description = "Kubernetes namespace where Kafka is deployed"
  type        = string
  default     = "kafka"
}

variable "kafka_cluster_name" {
  description = "Strimzi Kafka cluster name"
  type        = string
  default     = "kafka-cluster"
}

variable "kafka_topic_partitions" {
  description = "Partition count per SecGov, OpenTelemetry, and OPA workspace topic"
  type = object({
    audit_events               = number
    decision_audit_events      = number
    otel_logs                  = number
    otel_metrics               = number
    otel_traces                = number
    opa_create                  = number
    opa_update                  = number
    opa_delete                  = number
    opa_manage_workspace       = number
    opa_upsert_workspace       = number
    opa_upsert_workspace_role   = number
    opa_upsert_workspace_action = number
    opa_delete_workspace       = number
    opa_delete_workspace_role   = number
    opa_delete_workspace_action = number
  })
  default = {
    audit_events               = 3
    decision_audit_events      = 3
    otel_logs                  = 6
    otel_metrics               = 6
    otel_traces                = 6
    opa_create                  = 3
    opa_update                  = 3
    opa_delete                  = 3
    opa_manage_workspace       = 3
    opa_upsert_workspace       = 3
    opa_upsert_workspace_role   = 3
    opa_upsert_workspace_action = 3
    opa_delete_workspace       = 3
    opa_delete_workspace_role   = 3
    opa_delete_workspace_action = 3
  }

  validation {
    condition = (
      var.kafka_topic_partitions.audit_events >= 3 &&
      var.kafka_topic_partitions.decision_audit_events >= 3 &&
      var.kafka_topic_partitions.otel_logs >= 3 &&
      var.kafka_topic_partitions.otel_metrics >= 3 &&
      var.kafka_topic_partitions.otel_traces >= 3 &&
      var.kafka_topic_partitions.opa_create >= 3 &&
      var.kafka_topic_partitions.opa_update >= 3 &&
      var.kafka_topic_partitions.opa_delete >= 3 &&
      var.kafka_topic_partitions.opa_manage_workspace >= 3 &&
      var.kafka_topic_partitions.opa_upsert_workspace >= 3 &&
      var.kafka_topic_partitions.opa_upsert_workspace_role >= 3 &&
      var.kafka_topic_partitions.opa_upsert_workspace_action >= 3 &&
      var.kafka_topic_partitions.opa_delete_workspace >= 3 &&
      var.kafka_topic_partitions.opa_delete_workspace_role >= 3 &&
      var.kafka_topic_partitions.opa_delete_workspace_action >= 3
    )
    error_message = "All SecGov, OpenTelemetry, and OPA workspace topics must use at least 3 partitions."
  }
}

variable "kafka_topic_replication_factor" {
  description = "Replication factor for SecGov topics. Required when enable_kafka_topics is true."
  type        = number
  default     = null

  validation {
    condition     = var.kafka_topic_replication_factor == null || var.kafka_topic_replication_factor >= 1
    error_message = "kafka_topic_replication_factor must be null or >= 1."
  }

  validation {
    condition     = !var.enable_kafka_topics || var.kafka_topic_replication_factor != null
    error_message = "kafka_topic_replication_factor must be set (non-null) when enable_kafka_topics is true."
  }
}

variable "kafka_topic_retention_ms" {
  description = "Retention in milliseconds for SecGov topics. Required when enable_kafka_topics is true."
  type        = number
  default     = null

  validation {
    condition     = var.kafka_topic_retention_ms == null || var.kafka_topic_retention_ms > 0
    error_message = "kafka_topic_retention_ms must be null or > 0."
  }

  validation {
    condition     = !var.enable_kafka_topics || var.kafka_topic_retention_ms != null
    error_message = "kafka_topic_retention_ms must be set (non-null) when enable_kafka_topics is true."
  }
}

variable "kafka_topic_min_insync_replicas" {
  description = "Minimum in-sync replicas for SecGov topics. Required when enable_kafka_topics is true."
  type        = number
  default     = null

  validation {
    condition     = var.kafka_topic_min_insync_replicas == null || var.kafka_topic_min_insync_replicas >= 1
    error_message = "kafka_topic_min_insync_replicas must be null or >= 1."
  }

  validation {
    condition     = !var.enable_kafka_topics || var.kafka_topic_min_insync_replicas != null
    error_message = "kafka_topic_min_insync_replicas must be set (non-null) when enable_kafka_topics is true."
  }

  validation {
    condition     = var.kafka_topic_min_insync_replicas == null || var.kafka_topic_replication_factor != null
    error_message = "If kafka_topic_min_insync_replicas is set, kafka_topic_replication_factor must also be set."
  }

  validation {
    condition = (
      var.kafka_topic_min_insync_replicas == null ||
      var.kafka_topic_replication_factor == null ||
      var.kafka_topic_min_insync_replicas <= var.kafka_topic_replication_factor
    )
    error_message = "kafka_topic_min_insync_replicas must be <= kafka_topic_replication_factor."
  }
}

variable "kafka_topic_segment_bytes" {
  description = "Log segment size in bytes for SecGov topics"
  type        = number
  default     = 1073741824
}

variable "kafka_security_protocol" {
  description = "Kafka security protocol for SecGov producers/consumers"
  type        = string
  default     = "PLAINTEXT"
}

variable "kafka_sasl_mechanism" {
  description = "SASL mechanism for SecGov Kafka authentication"
  type        = string
  default     = "PLAIN"
}

# =============================================================================
# Audit Database Configuration
# =============================================================================

variable "audit_database_schema" {
  description = "PostgreSQL schema name for audit database"
  type        = string
  default     = "secgov_audit"
}

variable "audit_namespace" {
  description = "Kubernetes namespace for Audit"
  type        = string
  default     = "audit"
}

variable "audit_consumer_namespace_domain_event_router" {
  description = "Kubernetes namespace for the domain-event-router audit consumer"
  type        = string
  default     = "audit-domain-event-router"
}

variable "audit_consumer_namespace_audit_events" {
  description = "Kubernetes namespace for the audit-events consumer"
  type        = string
  default     = "audit-events"
}

variable "audit_consumer_namespace_decision_audit_events" {
  description = "Kubernetes namespace for the decision-audit-events consumer"
  type        = string
  default     = "decision-audit-events"
}

variable "security_api_namespace" {
  description = "Kubernetes namespace for the security-api deployment"
  type        = string
  default     = "security-api"
}

variable "audit_database_name" {
  description = "Name of the audit database to create"
  type        = string
  default     = "audit"
}

variable "audit_db_user" {
  description = "Database username for audit service"
  type        = string
  default     = "audit_user"
}

variable "audit_db_password" {
  description = "Database password for audit service (auto-generated if not provided)"
  type        = string
  default     = ""
  sensitive   = true
}

# =============================================================================
# Aurora/PostgreSQL Configuration
# =============================================================================

variable "use_aurora_ssm" {
  description = "Whether to read Aurora endpoint from SSM Parameter Store"
  type        = bool
  default     = true
}

variable "aurora_endpoint" {
  description = "Aurora PostgreSQL endpoint (only used if use_aurora_ssm is false)"
  type        = string
  default     = ""
}

variable "postgresql_admin_user" {
  description = "PostgreSQL admin user for creating database and users"
  type        = string
  default     = "admincoe"
}

variable "postgresql_admin_password" {
  description = "PostgreSQL admin password"
  type        = string
  default     = ""
  sensitive   = true
}

variable "postgresql_port" {
  description = "PostgreSQL port"
  type        = number
  default     = 5432
}

variable "postgresql_ssl_mode" {
  description = "PostgreSQL SSL mode (disable, require, verify-ca, verify-full)"
  type        = string
  default     = "require"
}

# =============================================================================
# Database Init Job Configuration
# =============================================================================

variable "db_init_image" {
  description = "Docker image for database initialization (psql client for DB/user setup)"
  type        = string
  default     = "postgres:15-alpine"
}

variable "flyway_image" {
  description = "Docker image for Flyway schema migrations"
  type        = string
  default     = "flyway/flyway:11-alpine"
}

variable "db_init_job_ttl_seconds" {
  description = "Time to live for completed jobs (in seconds)"
  type        = number
  default     = 300
}

variable "flyway_baseline_version" {
  description = "Flyway baseline version. Migrations up to and including this version are skipped. Set to 0 to run all migrations."
  type        = number
  default     = 0
}

# =============================================================================
# OTel Monitoring Configuration (used when enable_otel_monitoring = true)
# =============================================================================

variable "adot_namespace" {
  description = "Kubernetes namespace for the ADOT Collector"
  type        = string
  default     = "adot"
}

variable "adot_service_account_name" {
  description = "Kubernetes ServiceAccount name for the ADOT Collector (used for IRSA)"
  type        = string
  default     = "adot-collector"
}

variable "adot_release_name" {
  description = "Helm release name for the ADOT Collector"
  type        = string
  default     = "adot-collector"
}

variable "adot_chart_version" {
  description = "Version of the opentelemetry-collector Helm chart"
  type        = string
  default     = "0.108.0"
}

variable "adot_image_tag" {
  description = "ADOT Collector image tag (public.ecr.aws/aws-observability/aws-otel-collector)"
  type        = string
  default     = "v0.43.1"
}

variable "adot_deployment_mode" {
  description = "ADOT Collector deployment mode: deployment (single pod) or daemonset (one per node)"
  type        = string
  default     = "deployment"

  validation {
    condition     = contains(["deployment", "daemonset"], var.adot_deployment_mode)
    error_message = "adot_deployment_mode must be 'deployment' or 'daemonset'."
  }
}

variable "adot_resources" {
  description = "CPU/memory requests and limits for the ADOT Collector pod"
  type = object({
    requests_cpu    = string
    requests_memory = string
    limits_cpu      = string
    limits_memory   = string
  })
  default = {
    requests_cpu    = "200m"
    requests_memory = "256Mi"
    limits_cpu      = "1000m"
    limits_memory   = "512Mi"
  }
}

variable "consumer_resources" {
  description = "CPU/memory requests and limits for consumer pods"
  type = object({
    requests_cpu    = string
    requests_memory = string
    limits_cpu      = string
    limits_memory   = string
  })
  default = {
    requests_cpu    = "200m"
    requests_memory = "256Mi"
    limits_cpu      = "1000m"
    limits_memory   = "512Mi"
  }
}

variable "consumer_replicas" {
  description = "Number of consumer pod replicas to deploy"
  type        = number
  default     = 1
}

variable "consumer_log_level" {
  description = "Log level for consumer applications (DEBUG, INFO, WARN, ERROR)"
  type        = string
  default     = "INFO"
}

# =============================================================================
# Security API (control-plane-api) Pod Configuration
# =============================================================================

variable "control_plane_api_replicas" {
  description = "Number of security API pod replicas to deploy"
  type        = number
  default     = 2
}

variable "control_plane_api_resources" {
  description = "CPU/memory requests and limits for the security API pod"
  type = object({
    requests_cpu    = string
    requests_memory = string
    limits_cpu      = string
    limits_memory   = string
  })
  default = {
    requests_cpu    = "250m"
    requests_memory = "256Mi"
    limits_cpu      = "500m"
    limits_memory   = "512Mi"
  }
}

# =============================================================================
# SecGov PostgreSQL Connection Configuration
# Connection details for the Aurora PostgreSQL cluster used by the
# control-plane-api and maintenance-jobs services (waivers, evidence_packs tables).
# POSTGRES_HOST is derived from local.aurora_endpoint when enable_audit = true.
# Sensitive values (password, dsn) are written as SecureString and only
# created when non-empty; set ssm-fail-on-missing: false in the pipeline to
# handle environments where they are not yet provisioned.
# =============================================================================

# POSTGRES_HOST, POSTGRES_PORT, POSTGRES_DB, POSTGRES_USER, POSTGRES_PASSWORD
# are sourced from the existing audit module SSM params (/{env}/riai/audit/database_*).
# No Terraform variables are needed here — the pipeline reads them directly.

variable "secgov_postgres_pool_min" {
  description = "Minimum connection pool size for secgov services (POSTGRES_POOL_MIN)"
  type        = string
  default     = "1"
}

variable "secgov_postgres_pool_max" {
  description = "Maximum connection pool size for secgov services (POSTGRES_POOL_MAX)"
  type        = string
  default     = "10"
}

variable "secgov_postgres_table_waivers" {
  description = "PostgreSQL table name for waivers (POSTGRES_TABLE_WAIVERS)"
  type        = string
  default     = "waivers"
}

variable "secgov_postgres_table_evidence_packs" {
  description = "PostgreSQL table name for evidence packs (POSTGRES_TABLE_EVIDENCE_PACKS)"
  type        = string
  default     = "evidence_packs"
}

# =============================================================================
# Kafka SSL Certificate Configuration (SecGov-specific)
# Certificate and key material for mutual TLS Kafka connections.
# Written as SecureString and only created when non-empty.
# ssl_ca_location is sourced from /{env}/riai/kafka/ssl_ca_location (Kafka pipeline).
# =============================================================================

variable "kafka_ssl_certificate_location" {
  description = "Path or PEM content for the client TLS certificate (KAFKA_SSL_CERTIFICATE_LOCATION). Empty in PLAINTEXT/SASL_PLAINTEXT environments."
  type        = string
  default     = "not-configured"
}

variable "kafka_ssl_key_location" {
  description = "Path or PEM content for the client TLS key (KAFKA_SSL_KEY_LOCATION). Empty in PLAINTEXT/SASL_PLAINTEXT environments."
  type        = string
  default     = "not-configured"
}

variable "kafka_ssl_key_password" {
  description = "Password for the client TLS key (KAFKA_SSL_KEY_PASSWORD). Written as SecureString; only created when non-empty."
  type        = string
  sensitive   = true
  default     = "not-configured"
}


# =============================================================================
# Maintenance Jobs Configuration
# Controls the waiver expiry CronJob that runs inside the
# security-maintenance-jobs Kubernetes Deployment (internal Python scheduler).
# =============================================================================

variable "waiver_expiry_cron_schedule" {
  description = "Cron expression for the waiver expiry job internal scheduler (WAIVER_EXPIRY_CRON_SCHEDULE). Default: every 6 hours."
  type        = string
  default     = "0 */6 * * *"
}

variable "enable_waiver_expiry_scheduler" {
  description = "Toggle the waiver expiry scheduler on/off (ENABLE_WAIVER_EXPIRY_SCHEDULER)"
  type        = string
  default     = "true"

  validation {
    condition     = contains(["true", "false"], var.enable_waiver_expiry_scheduler)
    error_message = "enable_waiver_expiry_scheduler must be \"true\" or \"false\"."
  }
}

variable "maintenance_jobs_replicas" {
  description = "Number of maintenance-jobs pod replicas. Must be 1 — multiple instances would cause duplicate waiver expiry processing (MAINTENANCE_JOBS_REPLICAS)."
  type        = number
  default     = 1

  validation {
    condition     = var.maintenance_jobs_replicas == 1
    error_message = "maintenance_jobs_replicas must be 1 to avoid duplicate waiver expiry processing."
  }
}

variable "maintenance_jobs_resources" {
  description = "CPU/memory requests and limits for the security-maintenance-jobs pod"
  type = object({
    requests_cpu    = string
    requests_memory = string
    limits_cpu      = string
    limits_memory   = string
  })
  default = {
    requests_cpu    = "100m"
    requests_memory = "128Mi"
    limits_cpu      = "250m"
    limits_memory   = "256Mi"
  }
}

variable "kafka_exporter_port" {
  description = "Port on which the kafka-exporter Prometheus metrics endpoint is exposed"
  type        = number
  # Strimzi kafkaExporter and the explicit kubernetes_service in aws/kafka/kafka-core.tf
  # both use port 9404. The previous default of 9308 would silently produce no metrics.
  default = 9404
}

variable "otel_consumer_log_group_prefix" {
  description = "CloudWatch Logs group prefix for consumer logs. Defaults to /riai/{environment_name}/consumers when not set, ensuring each environment gets isolated log groups."
  type        = string
  default     = null
  nullable    = true
}

variable "otel_log_retention_days" {
  description = "CloudWatch log retention period in days for consumer log groups"
  type        = number
  default     = 30

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1827, 3653], var.otel_log_retention_days)
    error_message = "otel_log_retention_days must be a CloudWatch-supported value (1, 3, 5, 7, 14, 30, ...)."
  }
}

variable "otel_cloudwatch_metric_namespace" {
  description = "CloudWatch metric namespace for consumer custom metrics. Defaults to RIAI/{environment_name}/Consumers when not set, ensuring each environment's metrics are isolated."
  type        = string
  default     = null
  nullable    = true
}

variable "otel_consumer_lag_threshold" {
  description = "Kafka consumer group lag threshold (number of messages) that triggers the lag alarm"
  type        = number
  default     = 1000
}

variable "otel_lag_alarm_evaluation_periods" {
  description = "Number of consecutive 1-minute periods the lag must exceed threshold before alarming"
  type        = number
  default     = 5
}

variable "otel_pod_restart_threshold" {
  description = "Number of pod restarts in a 10-minute window that triggers the restart alarm"
  type        = number
  default     = 3
}

variable "otel_no_consumption_evaluation_periods" {
  description = "Number of consecutive 5-minute periods with zero consumption before alarming"
  type        = number
  default     = 3
}

variable "otel_pg_error_threshold" {
  description = "Number of PostgreSQL connection errors in a 2-minute window that triggers the alarm"
  type        = number
  default     = 5
}

variable "otel_alert_email" {
  description = "Email address for SNS alarm notifications. Leave empty to skip email subscription."
  type        = string
  default     = ""
}

variable "import_adot_log_group" {
  description = "Set to true in environments where ADOT pre-created the CloudWatch log group before Terraform managed it (guards against ResourceAlreadyExistsException). Defaults to false — safe for fresh environments. On the first apply after setting true, Terraform adopts the existing log group into state; revert to false afterwards. Requires OpenTofu >= 1.7.0."
  type        = bool
  default     = false
}

# =============================================================================
# Shared Application Configuration
# A single set of variables shared by control-plane-api and otel-consumer.
# Every variable maps 1:1 to a unified SSM parameter under
# /${env}/riai/secgov/<var_name>. Override per-environment in tfvars files.
# =============================================================================

# ── General ──────────────────────────────────────────────────────────────────

variable "pythonunbuffered" {
  description = "Disable Python output buffering (PYTHONUNBUFFERED)"
  type        = string
  default     = "1"
}

variable "log_level" {
  description = "Application log level for all SecGov services (LOG_LEVEL)"
  type        = string
  default     = "INFO"
}

variable "opa_authz_policy" {
  description = "OPA policy path used for authorisation decisions (OPA_AUTHZ_POLICY)"
  type        = string
  default     = "/v1/data/authz/v1/decision/decision"
}

variable "opa_policy_version" {
  description = "OPA policy schema version declared in decision requests (OPA_POLICY_VERSION)"
  type        = string
  default     = "v1.0.0"
}

variable "cors_origins" {
  description = "JSON array of allowed CORS origins (CORS_ORIGINS)"
  type        = string
  default     = "[\"http://localhost:3000\", \"http://127.0.0.1:3000\"]"
}

variable "enable_security_headers" {
  description = "Toggle security response headers (ENABLE_SECURITY_HEADERS)"
  type        = string
  default     = "true"
}

variable "decision_api_url" {
  description = "Internal URL for the decision API service (DECISION_API_URL)"
  type        = string
  default     = "http://security-api.security-api.svc.cluster.local:8003"
}

# ── Kafka ─────────────────────────────────────────────────────────────────────

variable "kafka_serialization" {
  description = "Kafka message serialization format (KAFKA_SERIALIZATION)"
  type        = string
  default     = "json"
}

variable "kafka_schema_registry_url" {
  description = "Schema Registry URL (KAFKA_SCHEMA_REGISTRY_URL)"
  type        = string
  default     = "http://localhost:8081"
}

# ── Kafka OTel Topics ─────────────────────────────────────────────────────────

variable "kafka_topic_traces" {
  description = "Kafka topic name for OTel trace events (KAFKA_TOPIC_TRACES)"
  type        = string
  default     = "otel-traces"
}

variable "kafka_topic_logs" {
  description = "Kafka topic name for OTel log events (KAFKA_TOPIC_LOGS)"
  type        = string
  default     = "otel-logs"
}

variable "kafka_topic_metrics" {
  description = "Kafka topic name for OTel metric events (KAFKA_TOPIC_METRICS)"
  type        = string
  default     = "otel-metrics"
}

# ── Kafka Producer ────────────────────────────────────────────────────────────

variable "kafka_producer_enable_idempotence" {
  description = "Enable idempotent Kafka producer (KAFKA_PRODUCER_ENABLE_IDEMPOTENCE)"
  type        = string
  default     = "true"
}

variable "kafka_producer_acks" {
  description = "Producer acknowledgement mode (KAFKA_PRODUCER_ACKS)"
  type        = string
  default     = "all"
}

variable "kafka_producer_retries" {
  description = "Number of producer retries on transient failures (KAFKA_PRODUCER_RETRIES)"
  type        = string
  default     = "3"
}

variable "kafka_producer_retry_backoff_ms" {
  description = "Backoff in ms between producer retries (KAFKA_PRODUCER_RETRY_BACKOFF_MS)"
  type        = string
  default     = "100"
}

variable "kafka_producer_linger_ms" {
  description = "Linger time in ms before the producer sends a batch (KAFKA_PRODUCER_LINGER_MS)"
  type        = string
  default     = "5"
}

variable "kafka_producer_batch_size" {
  description = "Maximum bytes per producer batch (KAFKA_PRODUCER_BATCH_SIZE)"
  type        = string
  default     = "16384"
}

variable "kafka_producer_compression_type" {
  description = "Producer message compression algorithm (KAFKA_PRODUCER_COMPRESSION_TYPE)"
  type        = string
  default     = "snappy"
}

variable "kafka_producer_flush_timeout_seconds" {
  description = "Seconds to wait when flushing the producer buffer on shutdown (KAFKA_PRODUCER_FLUSH_TIMEOUT_SECONDS)"
  type        = string
  default     = "10.0"
}

# ── Kafka Consumer ──────────────────────────────────────────────────────────────────

variable "kafka_consumer_topic" {
  description = "Kafka topic the control-plane-api consumer subscribes to (KAFKA_CONSUMER_TOPIC)"
  type        = string
  default     = "secgov.audit.events"
}

variable "kafka_consumer_group_id" {
  description = "Kafka consumer group ID for the control-plane-api (KAFKA_CONSUMER_GROUP_ID)"
  type        = string
  default     = "audit-events-consumer-group"
}

variable "kafka_consumer_auto_offset_reset" {
  description = "Auto offset reset strategy for the Kafka consumer (KAFKA_CONSUMER_AUTO_OFFSET_RESET)"
  type        = string
  default     = "earliest"
}

variable "kafka_consumer_enable_auto_commit" {
  description = "Enable automatic offset commit for the Kafka consumer (KAFKA_CONSUMER_ENABLE_AUTO_COMMIT)"
  type        = string
  default     = "false"
}

variable "kafka_consumer_max_poll_interval_ms" {
  description = "Maximum delay in ms between consumer poll calls (KAFKA_CONSUMER_MAX_POLL_INTERVAL_MS)"
  type        = string
  default     = "300000"
}

variable "kafka_consumer_session_timeout_ms" {
  description = "Kafka consumer session timeout in ms (KAFKA_CONSUMER_SESSION_TIMEOUT_MS)"
  type        = string
  default     = "45000"
}

variable "kafka_consumer_heartbeat_interval_ms" {
  description = "Interval in ms between consumer heartbeats (KAFKA_CONSUMER_HEARTBEAT_INTERVAL_MS)"
  type        = string
  default     = "3000"
}

variable "kafka_consumer_poll_timeout_seconds" {
  description = "Timeout in seconds for each consumer poll call (KAFKA_CONSUMER_POLL_TIMEOUT_SECONDS)"
  type        = string
  default     = "1.0"
}

# ── Kafka Decision Audit ──────────────────────────────────────────────────────

variable "kafka_decision_audit_service" {
  description = "Logical service name stamped on decision audit events (KAFKA_DECISION_AUDIT_SERVICE)"
  type        = string
  default     = "decision-service"
}

variable "kafka_decision_audit_event_version" {
  description = "Schema version for decision audit events (KAFKA_DECISION_AUDIT_EVENT_VERSION)"
  type        = string
  default     = "1.0"
}

variable "kafka_decision_audit_event_type_base" {
  description = "Base event type string for decision audit events (KAFKA_DECISION_AUDIT_EVENT_TYPE_BASE)"
  type        = string
  default     = "policy.decision.made"
}

# ── OpenTelemetry ─────────────────────────────────────────────────────────────

variable "otel_enabled" {
  description = "Master switch to activate the OTel SDK (OTEL_ENABLED)"
  type        = string
  default     = "true"
}

variable "control_plane_api_otel_service_name" {
  description = "OTel service name for the control-plane-api (OTEL_SERVICE_NAME)"
  type        = string
  default     = "control-plane-api"
}

variable "otel_consumer_otel_service_name" {
  description = "OTel service name for the otel-consumer (OTEL_SERVICE_NAME)"
  type        = string
  default     = "otel-consumer"
}

variable "otel_traces_exporter" {
  description = "OTel traces exporter protocol (OTEL_TRACES_EXPORTER)"
  type        = string
  default     = "otlp"
}

variable "otel_metrics_exporter" {
  description = "OTel metrics exporter protocol (OTEL_METRICS_EXPORTER)"
  type        = string
  default     = "otlp"
}

variable "otel_logs_exporter" {
  description = "OTel logs exporter protocol (OTEL_LOGS_EXPORTER)"
  type        = string
  default     = "otlp"
}

variable "otel_exporter_otlp_endpoint" {
  description = "OTLP gRPC endpoint for all SecGov services (OTEL_EXPORTER_OTLP_ENDPOINT)"
  type        = string
  default     = "http://adot-collector-opentelemetry-collector.adot.svc.cluster.local:4317"
}

variable "otel_exporter_otlp_protocol" {
  description = "OTLP transport protocol (OTEL_EXPORTER_OTLP_PROTOCOL)"
  type        = string
  default     = "grpc"
}

variable "otel_xray_log_correlation" {
  description = "Enable X-Ray trace ID injection into logs (OTEL_XRAY_LOG_CORRELATION)"
  type        = string
  default     = "true"
}

# =============================================================================
# OPA Management Consumer Configuration
# (enable_opa_management gates all SSM outputs in the opa-management block)
# =============================================================================

variable "enable_opa_management" {
  description = "Enable OPA Management SSM parameters. Set true in environments where the OPA Management service is deployed."
  type        = bool
  default     = true
}

variable "opa_management_log_level" {
  description = "Log level for the OPA Management consumer (LOG_LEVEL)"
  type        = string
  default     = "INFO"
}

variable "opa_management_consumer_replicas" {
  description = "Number of OPA Management consumer pod replicas (REPLICAS)"
  type        = number
  default     = 1

  validation {
    condition     = var.opa_management_consumer_replicas >= 1
    error_message = "opa_management_consumer_replicas must be >= 1."
  }
}

variable "opa_management_consumer_requests_cpu" {
  description = "CPU request for the OPA Management consumer pod (CPU_REQUEST)"
  type        = string
  default     = "100m"
}

variable "opa_management_consumer_limits_cpu" {
  description = "CPU limit for the OPA Management consumer pod (CPU_LIMIT)"
  type        = string
  default     = "500m"
}

variable "opa_management_consumer_requests_memory" {
  description = "Memory request for the OPA Management consumer pod (MEMORY_REQUEST)"
  type        = string
  default     = "256Mi"
}

variable "opa_management_consumer_limits_memory" {
  description = "Memory limit for the OPA Management consumer pod (MEMORY_LIMIT)"
  type        = string
  default     = "512Mi"
}

# --- Kafka consumer settings ---

variable "opa_management_kafka_consumer_topics" {
  description = "Comma-separated Kafka topics the OPA Management consumer subscribes to (KAFKA_CONSUMER_TOPICS)"
  type        = string
  default     = "opa_create,opa_update,opa_delete,opa_manage_workspace"
}

variable "opa_management_kafka_consumer_group_id" {
  description = "Kafka consumer group ID for the OPA Management consumer (KAFKA_CONSUMER_GROUP_ID)"
  type        = string
  default     = "opa-management-consumer-group"
}

variable "opa_management_kafka_consumer_auto_offset_reset" {
  description = "Kafka auto.offset.reset policy for the OPA Management consumer (KAFKA_CONSUMER_AUTO_OFFSET_RESET)"
  type        = string
  default     = "earliest"
}

variable "opa_management_kafka_consumer_enable_auto_commit" {
  description = "Whether the OPA Management consumer auto-commits offsets (KAFKA_CONSUMER_ENABLE_AUTO_COMMIT)"
  type        = string
  default     = "false"
}

variable "opa_management_kafka_consumer_max_poll_interval_ms" {
  description = "max.poll.interval.ms for the OPA Management consumer (KAFKA_CONSUMER_MAX_POLL_INTERVAL_MS)"
  type        = string
  default     = "300000"
}

variable "opa_management_kafka_consumer_session_timeout_ms" {
  description = "session.timeout.ms for the OPA Management consumer (KAFKA_CONSUMER_SESSION_TIMEOUT_MS)"
  type        = string
  default     = "45000"
}

variable "opa_management_kafka_consumer_heartbeat_interval_ms" {
  description = "heartbeat.interval.ms for the OPA Management consumer (KAFKA_CONSUMER_HEARTBEAT_INTERVAL_MS)"
  type        = string
  default     = "3000"
}

variable "opa_management_kafka_consumer_poll_timeout_seconds" {
  description = "Poll timeout in seconds for the OPA Management consumer (KAFKA_CONSUMER_POLL_TIMEOUT_SECONDS)"
  type        = string
  default     = "1.0"
}

variable "opa_management_kafka_audit_topic" {
  description = "Kafka topic the OPA Management consumer publishes audit events to (KAFKA_AUDIT_TOPIC)"
  type        = string
  default     = "secgov.audit.events"
}

# --- GitHub integration settings ---

# GitHub integration params are sourced from the canonical opa_mgmt_* variables
# shared with 312826_OPA-Management (see opa_mgmt_github_* variables below).

# ── OPA ──────────────────────────────────────────────────────────────────────

variable "opa_mgmt_opa_rules_root" {
  description = "OPA rules root path used by the management API (OPA_RULES_ROOT)"
  type        = string
  default     = "data/v1/tenants"
}

# ── GitHub ───────────────────────────────────────────────────────────────────

variable "opa_mgmt_github_pat" {
  description = "GitHub Personal Access Token for OPA Management. Pass via TF_VAR_opa_mgmt_github_pat. Empty when using GitHub App auth."
  type        = string
  sensitive   = true
  default     = "default"
}

variable "opa_mgmt_github_owner" {
  description = "GitHub organisation/owner for OPA policy repository (GITHUB_OWNER)"
  type        = string
  default     = "Accenture-NEU"
}

variable "opa_mgmt_github_repo" {
  description = "GitHub repository name for OPA policies (GITHUB_REPO)"
  type        = string
  default     = "312826_OPA"
}

variable "opa_mgmt_github_target_branch" {
  description = "Target branch for OPA policy commits (GITHUB_TARGET_BRANCH). When empty, defaults to env/<environment_name>."
  type        = string
  default     = "dev"
}

variable "opa_mgmt_github_app_id" {
  description = "GitHub App ID for OPA Management authentication (GITHUB_APP_ID)"
  type        = string
  default     = "4004795"
}

variable "opa_mgmt_github_app_installation_id" {
  description = "GitHub App installation ID (GITHUB_APP_INSTALLATION_ID)"
  type        = string
  default     = ""
}

variable "opa_mgmt_github_app_jwt_lifetime_seconds" {
  description = "GitHub App JWT lifetime in seconds, must be <= 600 (GITHUB_APP_JWT_LIFETIME_SECONDS)"
  type        = string
  default     = "540"
}

variable "opa_mgmt_github_app_token_refresh_skew_minutes" {
  description = "Minutes before expiry to refresh GitHub App token (GITHUB_APP_TOKEN_REFRESH_SKEW_MINUTES)"
  type        = string
  default     = "5"
}

variable "opa_mgmt_github_app_private_key" {
  description = "GitHub App private key PEM content. Pass via TF_VAR_opa_mgmt_github_app_private_key."
  type        = string
  sensitive   = true
  default     = ""
}

variable "opa_mgmt_github_auth_method" {
  description = "GitHub authentication method for OPA Management: 'github_app' or 'pat' (GITHUB_AUTH_METHOD)"
  type        = string
  default     = "github_app"

  validation {
    condition     = contains(["github_app", "pat"], var.opa_mgmt_github_auth_method)
    error_message = "opa_mgmt_github_auth_method must be 'github_app' or 'pat'."
  }
}

variable "opa_mgmt_github_api_url" {
  description = "GitHub API base URL for OPA Management (GITHUB_API_URL)"
  type        = string
  default     = "https://api.github.com"
}

variable "opa_mgmt_github_app_private_key_path" {
  description = "Path to GitHub App private key file inside the container — leave empty when using GITHUB_APP_PRIVATE_KEY env var (GITHUB_APP_PRIVATE_KEY_PATH)"
  type        = string
  default     = "not-configured"
}

# ── Keycloak (OPA Management–specific) ───────────────────────────────────────

variable "opa_mgmt_keycloak_redirect_uri" {
  description = "OIDC redirect URI for OPA Management login callback (KEYCLOAK_REDIRECT_URI)"
  type        = string
  default     = "http://localhost:8002/auth/callback"
}

variable "opa_mgmt_keycloak_scopes" {
  description = "OIDC scopes requested during login (KEYCLOAK_SCOPES)"
  type        = string
  default     = "openid profile email"
}

variable "opa_mgmt_keycloak_idp_hint" {
  description = "Keycloak IDP hint to skip login screen — set to ESO alias if applicable (KEYCLOAK_IDP_HINT)"
  type        = string
  default     = "accenture-oidc"
}

variable "opa_mgmt_keycloak_frontend_url" {
  description = "Frontend URL for post-login redirect (KEYCLOAK_FRONTEND_URL)"
  type        = string
  default     = "http://localhost:5173"
}

variable "opa_mgmt_cookie_secure" {
  description = "Set Secure flag on auth cookies (COOKIE_SECURE)"
  type        = string
  default     = "true"
}

variable "opa_mgmt_auth_cookie_name" {
  description = "Name of the authentication cookie (AUTH_COOKIE_NAME)"
  type        = string
  default     = "access_token"
}

variable "opa_mgmt_session_secret" {
  description = "Session middleware secret key. Pass via TF_VAR_opa_mgmt_session_secret."
  type        = string
  sensitive   = true
  default     = "local-dev-session-secret"
}

# ── Decision API ─────────────────────────────────────────────────────────────

variable "opa_mgmt_decision_api_timeout_seconds" {
  description = "HTTP timeout in seconds for Decision API calls (DECISION_API_TIMEOUT_SECONDS)"
  type        = string
  default     = "10.0"
}

# ── PostgreSQL (OPA Management–specific) ─────────────────────────────────────

variable "opa_mgmt_postgres_schema" {
  description = "PostgreSQL schema for OPA Management jobs table (POSTGRES_SCHEMA)"
  type        = string
  default     = "secgov_opa_management_jobs"
}

variable "opa_mgmt_postgres_table_opa_management_jobs" {
  description = "PostgreSQL table name for OPA Management jobs (POSTGRES_TABLE_OPA_MANAGEMENT_JOBS)"
  type        = string
  default     = "opa_management_jobs"
}

variable "opa_mgmt_postgres_dsn" {
  description = "Full PostgreSQL DSN override. When set, individual POSTGRES_HOST/PORT/DB/USER/PASSWORD are ignored. Pass via TF_VAR_opa_mgmt_postgres_dsn."
  type        = string
  sensitive   = true
  default     = ""
}

# ── Pod Resources & Scaling (Backend + Frontend) ──────────────────────────

variable "opa_management_backend_resources" {
  description = "CPU/memory requests and limits for OPA Management backend pods"
  type = object({
    requests_cpu    = string
    requests_memory = string
    limits_cpu      = string
    limits_memory   = string
  })
  default = {
    requests_cpu    = "250m"
    requests_memory = "256Mi"
    limits_cpu      = "500m"
    limits_memory   = "512Mi"
  }
}

variable "opa_management_backend_replicas" {
  description = "Number of OPA Management backend pod replicas"
  type        = number
  default     = 1
}

variable "opa_management_web_resources" {
  description = "CPU/memory requests and limits for OPA Management web (frontend) pods"
  type = object({
    requests_cpu    = string
    requests_memory = string
    limits_cpu      = string
    limits_memory   = string
  })
  default = {
    requests_cpu    = "100m"
    requests_memory = "128Mi"
    limits_cpu      = "500m"
    limits_memory   = "256Mi"
  }
}

variable "opa_management_web_replicas" {
  description = "Number of OPA Management web (frontend) pod replicas"
  type        = number
  default     = 1
}

# Legacy aliases for backward compatibility (deprecated)
variable "opa_mgmt_resources" {
  description = "DEPRECATED: Use opa_management_backend_resources instead"
  type = object({
    requests_cpu    = string
    requests_memory = string
    limits_cpu      = string
    limits_memory   = string
  })
  default = {
    requests_cpu    = "250m"
    requests_memory = "256Mi"
    limits_cpu      = "500m"
    limits_memory   = "512Mi"
  }
}

variable "opa_mgmt_replicas" {
  description = "DEPRECATED: Use opa_management_backend_replicas instead"
  type        = number
  default     = 1
}

# ── Kafka Signal Topics (OPA Management backend) ─────────────────────────────

variable "opa_mgmt_kafka_signal_create" {
  description = "Kafka topic name for OPA policy create signals (KAFKA_SIGNAL_CREATE)"
  type        = string
  default     = "opa_create"
}

variable "opa_mgmt_kafka_signal_update" {
  description = "Kafka topic name for OPA policy update signals (KAFKA_SIGNAL_UPDATE)"
  type        = string
  default     = "opa_update"
}

variable "opa_mgmt_kafka_signal_manage_workspace" {
  description = "Kafka topic name for OPA workspace management signals (KAFKA_SIGNAL_MANAGE_WORKSPACE)"
  type        = string
  default     = "opa_manage_workspace"
}
