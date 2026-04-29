# =============================================================================
# AWS Configuration
# =============================================================================

variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "environment_name" {
  description = "Environment name used for SSM parameter paths (e.g., devops03, prod01)"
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
  description = "Client identifier (e.g., devops03, pesb01)"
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
  description = "Partition count per SecGov topic"
  type = object({
    audit_events          = number
    decision_audit_events = number
    otel_logs             = number
    otel_metrics          = number
    otel_traces           = number
  })
  default = {
    audit_events          = 3
    decision_audit_events = 3
    otel_logs             = 6
    otel_metrics          = 6
    otel_traces           = 6
  }

  validation {
    condition = (
      var.kafka_topic_partitions.audit_events >= 3 &&
      var.kafka_topic_partitions.decision_audit_events >= 3 &&
      var.kafka_topic_partitions.otel_logs >= 3 &&
      var.kafka_topic_partitions.otel_metrics >= 3 &&
      var.kafka_topic_partitions.otel_traces >= 3
    )
    error_message = "All SecGov and OpenTelemetry topics must use at least 3 partitions."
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

variable "kafka_exporter_port" {
  description = "Port on which the kafka-exporter Prometheus metrics endpoint is exposed"
  type        = number
  default     = 9308
}

variable "otel_consumer_log_group_prefix" {
  description = "CloudWatch Logs group prefix for audit consumer logs. Defaults to /riai/{environment_name}/audit-consumers when not set, ensuring each environment gets isolated log groups."
  type        = string
  default     = null
  nullable    = true
}

variable "otel_log_retention_days" {
  description = "CloudWatch log retention period in days for audit consumer log groups"
  type        = number
  default     = 30

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1827, 3653], var.otel_log_retention_days)
    error_message = "otel_log_retention_days must be a CloudWatch-supported value (1, 3, 5, 7, 14, 30, ...)."
  }
}

variable "otel_cloudwatch_metric_namespace" {
  description = "CloudWatch metric namespace for audit consumer custom metrics. Defaults to RIAI/{environment_name}/AuditConsumers when not set, ensuring each environment's metrics are isolated."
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

# =============================================================================
# OTel Consumer Application Configuration
# Defaults mirror the values hard-coded in k8s/base/deployment.yaml so that
# every environment variable has a corresponding SSM parameter that can be
# overridden per environment via tfvars without touching the K8s manifests.
# =============================================================================

# ── General ──────────────────────────────────────────────────────────────────

variable "otel_consumer_pythonunbuffered" {
  description = "Disable Python output buffering in the otel-consumer container (PYTHONUNBUFFERED)"
  type        = string
  default     = "1"
}

variable "otel_consumer_log_level" {
  description = "Application log level for the otel-consumer (LOG_LEVEL)"
  type        = string
  default     = "INFO"
}

variable "otel_consumer_opa_authz_policy" {
  description = "OPA policy path used for authorisation decisions by the otel-consumer (OPA_AUTHZ_POLICY)"
  type        = string
  default     = "/v1/data/authz/v1/decision/decision"
}

variable "otel_consumer_opa_policy_version" {
  description = "OPA policy schema version declared in decision requests (OPA_POLICY_VERSION)"
  type        = string
  default     = "v1.0.0"
}

variable "otel_consumer_cors_origins" {
  description = "JSON array of allowed CORS origins for the otel-consumer (CORS_ORIGINS)"
  type        = string
  default     = "[\"http://localhost:3000\", \"http://127.0.0.1:3000\"]"
}

variable "otel_consumer_enable_security_headers" {
  description = "Whether the otel-consumer injects security response headers (ENABLE_SECURITY_HEADERS)"
  type        = string
  default     = "true"
}

# ── OpenTelemetry ─────────────────────────────────────────────────────────────

variable "otel_consumer_otel_enabled" {
  description = "Enable OTel instrumentation in the otel-consumer (OTEL_ENABLED)"
  type        = string
  default     = "true"
}

variable "otel_consumer_otel_service_name" {
  description = "OTel service name for the otel-consumer (OTEL_SERVICE_NAME)"
  type        = string
  default     = "otel-consumer"
}

variable "otel_consumer_otel_traces_exporter" {
  description = "OTel traces exporter for the otel-consumer (OTEL_TRACES_EXPORTER)"
  type        = string
  default     = "otlp"
}

variable "otel_consumer_otel_metrics_exporter" {
  description = "OTel metrics exporter for the otel-consumer (OTEL_METRICS_EXPORTER)"
  type        = string
  default     = "otlp"
}

variable "otel_consumer_otel_logs_exporter" {
  description = "OTel logs exporter for the otel-consumer (OTEL_LOGS_EXPORTER)"
  type        = string
  default     = "otlp"
}

variable "otel_consumer_otel_exporter_otlp_protocol" {
  description = "OTLP transport protocol for the otel-consumer (OTEL_EXPORTER_OTLP_PROTOCOL)"
  type        = string
  default     = "grpc"
}

variable "otel_consumer_otel_xray_log_correlation" {
  description = "Enable X-Ray trace ID injection into logs for the otel-consumer (OTEL_XRAY_LOG_CORRELATION)"
  type        = string
  default     = "true"
}

# =============================================================================
# Control Plane API — Application Configuration
# Defaults mirror the values hard-coded in k8s/base/deployment.yaml so that
# every environment variable has a corresponding SSM parameter that can be
# overridden per environment via tfvars without touching the K8s manifests.
# =============================================================================

# ── General ──────────────────────────────────────────────────────────────────

variable "control_plane_api_log_level" {
  description = "Log level for the control-plane-api application (LOG_LEVEL)"
  type        = string
  default     = "INFO"
}

variable "control_plane_api_opa_authz_policy" {
  description = "OPA policy path used for authorisation decisions (OPA_AUTHZ_POLICY)"
  type        = string
  default     = "/v1/data/authz/v1/decision/decision"
}

variable "control_plane_api_opa_policy_version" {
  description = "OPA policy schema version declared in decision requests (OPA_POLICY_VERSION)"
  type        = string
  default     = "v1.0.0"
}

variable "control_plane_api_cors_origins" {
  description = "JSON array of allowed CORS origins for the control-plane-api (CORS_ORIGINS)"
  type        = string
  default     = "[\"http://localhost:3000\", \"http://127.0.0.1:3000\"]"
}

variable "control_plane_api_enable_security_headers" {
  description = "Whether the control-plane-api injects security response headers (ENABLE_SECURITY_HEADERS)"
  type        = string
  default     = "true"
}

# ── Kafka ─────────────────────────────────────────────────────────────────────

variable "control_plane_api_kafka_serialization" {
  description = "Message serialization format for the control-plane-api Kafka producer (KAFKA_SERIALIZATION)"
  type        = string
  default     = "json"
}

variable "control_plane_api_kafka_schema_registry_url" {
  description = "Schema Registry URL used by the control-plane-api (KAFKA_SCHEMA_REGISTRY_URL)"
  type        = string
  default     = "http://localhost:8081"
}

# ── Kafka Producer ────────────────────────────────────────────────────────────

variable "control_plane_api_kafka_producer_enable_idempotence" {
  description = "Enable idempotent producer on the control-plane-api Kafka producer (KAFKA_PRODUCER_ENABLE_IDEMPOTENCE)"
  type        = string
  default     = "true"
}

variable "control_plane_api_kafka_producer_acks" {
  description = "Producer acknowledgement mode (KAFKA_PRODUCER_ACKS)"
  type        = string
  default     = "all"
}

variable "control_plane_api_kafka_producer_retries" {
  description = "Number of producer retries on transient failures (KAFKA_PRODUCER_RETRIES)"
  type        = string
  default     = "3"
}

variable "control_plane_api_kafka_producer_retry_backoff_ms" {
  description = "Backoff in milliseconds between producer retries (KAFKA_PRODUCER_RETRY_BACKOFF_MS)"
  type        = string
  default     = "100"
}

variable "control_plane_api_kafka_producer_linger_ms" {
  description = "Time in milliseconds the producer will wait before sending a batch (KAFKA_PRODUCER_LINGER_MS)"
  type        = string
  default     = "5"
}

variable "control_plane_api_kafka_producer_batch_size" {
  description = "Maximum number of bytes per producer batch (KAFKA_PRODUCER_BATCH_SIZE)"
  type        = string
  default     = "16384"
}

variable "control_plane_api_kafka_producer_compression_type" {
  description = "Producer message compression algorithm (KAFKA_PRODUCER_COMPRESSION_TYPE)"
  type        = string
  default     = "snappy"
}

variable "control_plane_api_kafka_producer_flush_timeout_seconds" {
  description = "Seconds to wait when flushing the producer buffer on shutdown (KAFKA_PRODUCER_FLUSH_TIMEOUT_SECONDS)"
  type        = string
  default     = "10.0"
}

# ── Kafka Topics ──────────────────────────────────────────────────────────────

variable "control_plane_api_kafka_topic_traces" {
  description = "Kafka topic name for OTel trace events (KAFKA_TOPIC_TRACES)"
  type        = string
  default     = "otel-traces"
}

variable "control_plane_api_kafka_topic_logs" {
  description = "Kafka topic name for OTel log events (KAFKA_TOPIC_LOGS)"
  type        = string
  default     = "otel-logs"
}

variable "control_plane_api_kafka_topic_metrics" {
  description = "Kafka topic name for OTel metric events (KAFKA_TOPIC_METRICS)"
  type        = string
  default     = "otel-metrics"
}

# ── Kafka Decision Audit ──────────────────────────────────────────────────────

variable "control_plane_api_kafka_decision_audit_service" {
  description = "Logical service name stamped on decision audit events (KAFKA_DECISION_AUDIT_SERVICE)"
  type        = string
  default     = "decision-service"
}

variable "control_plane_api_kafka_decision_audit_event_version" {
  description = "Schema version for decision audit events (KAFKA_DECISION_AUDIT_EVENT_VERSION)"
  type        = string
  default     = "1.0"
}

variable "control_plane_api_kafka_decision_audit_event_type_base" {
  description = "Base event type string for decision audit events (KAFKA_DECISION_AUDIT_EVENT_TYPE_BASE)"
  type        = string
  default     = "policy.decision.made"
}

# ── OpenTelemetry ─────────────────────────────────────────────────────────────

variable "control_plane_api_otel_enabled" {
  description = "Master switch to activate the OTel SDK in the control-plane-api (OTEL_ENABLED)"
  type        = string
  default     = "true"
}

variable "control_plane_api_otel_exporter_otlp_endpoint" {
  description = "OTLP gRPC endpoint the control-plane-api sends telemetry to (OTEL_EXPORTER_OTLP_ENDPOINT)"
  type        = string
  default     = "http://adot-collector-opentelemetry-collector.adot.svc.cluster.local:4317"
}

variable "control_plane_api_pythonunbuffered" {
  description = "Disable Python output buffering in the control-plane-api container (PYTHONUNBUFFERED)"
  type        = string
  default     = "1"
}

variable "control_plane_api_otel_service_name" {
  description = "OTel service name reported by the control-plane-api to the collector (OTEL_SERVICE_NAME)"
  type        = string
  default     = "control-plane-api"
}

variable "control_plane_api_otel_traces_exporter" {
  description = "OTel traces exporter protocol for the control-plane-api (OTEL_TRACES_EXPORTER)"
  type        = string
  default     = "otlp"
}

variable "control_plane_api_otel_metrics_exporter" {
  description = "OTel metrics exporter protocol for the control-plane-api (OTEL_METRICS_EXPORTER)"
  type        = string
  default     = "otlp"
}

variable "control_plane_api_otel_logs_exporter" {
  description = "OTel logs exporter protocol for the control-plane-api (OTEL_LOGS_EXPORTER)"
  type        = string
  default     = "otlp"
}

variable "control_plane_api_otel_exporter_otlp_protocol" {
  description = "OTLP transport protocol used by the control-plane-api (OTEL_EXPORTER_OTLP_PROTOCOL)"
  type        = string
  default     = "grpc"
}

variable "control_plane_api_otel_xray_log_correlation" {
  description = "Enable X-Ray trace ID injection into logs for the control-plane-api (OTEL_XRAY_LOG_CORRELATION)"
  type        = string
  default     = "true"
}
