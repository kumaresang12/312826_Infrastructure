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
  })
  default = {
    audit_events          = 3
    decision_audit_events = 3
  }

  validation {
    condition = (
      var.kafka_topic_partitions.audit_events >= 3 &&
      var.kafka_topic_partitions.decision_audit_events >= 3
    )
    error_message = "Both SecGov topics must use at least 3 partitions."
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
  default     = "SASL_PLAINTEXT"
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
  description = "CloudWatch Logs group prefix for audit consumer logs"
  type        = string
  default     = "/riai/audit-consumers"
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
  description = "CloudWatch metric namespace for audit consumer custom metrics"
  type        = string
  default     = "RIAI/AuditConsumers"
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
