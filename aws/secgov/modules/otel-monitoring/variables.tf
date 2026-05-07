# =============================================================================
# OTel Monitoring Sub-Module Variables
# =============================================================================

# -----------------------------------------------------------------------------
# AWS / Environment (passed from secgov root)
# -----------------------------------------------------------------------------

variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "environment_name" {
  description = "Environment name used for resource naming and SSM paths (e.g., devops03, prod01)"
  type        = string
}

variable "client_id" {
  description = "Client identifier (e.g., devops03, pesb01)"
  type        = string
}

# -----------------------------------------------------------------------------
# EKS / OIDC (passed from secgov locals via SSM)
# -----------------------------------------------------------------------------

variable "eks_cluster_name" {
  description = "EKS cluster name — used for resource detection and IAM policy ARN"
  type        = string
}

variable "eks_oidc_provider_arn" {
  description = "EKS OIDC provider ARN for IRSA trust policy"
  type        = string
}

variable "eks_oidc_provider_url" {
  description = "EKS OIDC provider URL for IRSA trust policy (without https://)"
  type        = string
}

# -----------------------------------------------------------------------------
# ADOT Collector — Kubernetes / Helm
# -----------------------------------------------------------------------------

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

# -----------------------------------------------------------------------------
# Kafka — used in ADOT scrape config and alarm dimensions
# -----------------------------------------------------------------------------

variable "kafka_namespace" {
  description = "Kubernetes namespace where Kafka (Strimzi) is deployed"
  type        = string
  default     = "kafka"
}

variable "kafka_cluster_name" {
  description = "Strimzi Kafka cluster name — used to resolve kafka-exporter service"
  type        = string
  default     = "kafka-cluster"
}

variable "kafka_exporter_port" {
  description = "Port on which the Strimzi built-in kafkaExporter Prometheus metrics endpoint is exposed (default 9404)"
  type        = number
  default     = 9404
}

variable "kafka_bootstrap_servers" {
  description = "Kafka bootstrap servers for the ADOT kafkareceiver (e.g. kafka-cluster-kafka-bootstrap.kafka.svc.cluster.local:9092)"
  type        = string
}

variable "kafka_security_protocol" {
  description = "Kafka security protocol for the ADOT kafkareceiver (PLAINTEXT or SASL_PLAINTEXT)"
  type        = string
  default     = "PLAINTEXT"
}

variable "kafka_sasl_mechanism" {
  description = "SASL mechanism for the ADOT kafkareceiver (PLAIN, SCRAM-SHA-256, etc.). Ignored when kafka_security_protocol is PLAINTEXT."
  type        = string
  default     = "PLAIN"
}

variable "kafka_sasl_username" {
  description = "SASL username for the ADOT kafkareceiver. Leave empty when kafka_security_protocol is PLAINTEXT."
  type        = string
  default     = ""
  sensitive   = true
}

variable "kafka_sasl_password" {
  description = "SASL password for the ADOT kafkareceiver. Leave empty when kafka_security_protocol is PLAINTEXT."
  type        = string
  default     = ""
  sensitive   = true
}

variable "kafka_otel_topic_logs" {
  description = "Kafka topic that the control-plane-api KafkaLogExporter writes to"
  type        = string
  default     = "otel-logs"
}

variable "kafka_otel_topic_traces" {
  description = "Kafka topic that the control-plane-api KafkaSpanExporter writes to"
  type        = string
  default     = "otel-traces"
}

variable "kafka_otel_topic_metrics" {
  description = "Kafka topic that the control-plane-api KafkaMetricExporter writes to"
  type        = string
  default     = "otel-metrics"
}

# -----------------------------------------------------------------------------
# Consumer Applications
# -----------------------------------------------------------------------------

variable "consumer_namespaces" {
  description = "Kubernetes namespaces for each audit consumer. Each consumer runs in its own isolated namespace."
  type = object({
    domain_event_router   = string
    audit_events          = string
    decision_audit_events = string
  })
  default = {
    domain_event_router   = "audit-domain-event-router"
    audit_events          = "audit-events"
    decision_audit_events = "decision-audit-events"
  }
}

variable "security_api_namespace" {
  description = "Kubernetes namespace for the security-api deployment"
  type        = string
  default     = "security-api"
}

variable "consumer_log_group_prefix" {
  description = "CloudWatch Logs group prefix for audit consumer logs"
  type        = string
  default     = "/riai/audit-consumers"
}

variable "log_retention_days" {
  description = "CloudWatch log retention period in days"
  type        = number
  default     = 30

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1827, 3653], var.log_retention_days)
    error_message = "log_retention_days must be a CloudWatch-supported value (1, 3, 5, 7, 14, 30, ...)."
  }
}

# -----------------------------------------------------------------------------
# CloudWatch
# -----------------------------------------------------------------------------

variable "cloudwatch_metric_namespace" {
  description = "CloudWatch metric namespace for audit consumer custom metrics"
  type        = string
  default     = "RIAI/AuditConsumers"
}

# -----------------------------------------------------------------------------
# Alarm Thresholds
# -----------------------------------------------------------------------------

variable "consumer_lag_threshold" {
  description = "Kafka consumer group lag threshold (number of messages) that triggers the lag alarm"
  type        = number
  default     = 1000
}

variable "lag_alarm_evaluation_periods" {
  description = "Number of consecutive 1-minute periods the lag must exceed threshold before alarming"
  type        = number
  default     = 5
}

variable "pod_restart_threshold" {
  description = "Number of pod restarts in a 10-minute window that triggers the restart alarm"
  type        = number
  default     = 3
}

variable "no_consumption_evaluation_periods" {
  description = "Number of consecutive 5-minute periods with zero consumption before alarming"
  type        = number
  default     = 3
}

variable "pg_error_threshold" {
  description = "Number of PostgreSQL connection errors in a 2-minute window that triggers the alarm"
  type        = number
  default     = 5
}

variable "alert_email" {
  description = "Email address for SNS alarm notifications. Leave empty to skip email subscription."
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# Tagging (passed from secgov root common_tags)
# -----------------------------------------------------------------------------

variable "tags" {
  description = "Tags merged into all resources (should be secgov root common_tags)"
  type        = map(string)
  default     = {}
}
