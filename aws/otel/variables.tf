# =============================================================================
# Variables — OTEL / ADOT Module
# =============================================================================

# -----------------------------------------------------------------------------
# AWS / Environment
# -----------------------------------------------------------------------------

variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "environment_name" {
  description = "Environment name used for SSM parameter paths and resource naming (e.g., devops03, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Environment type (sandbox, development, test, performance, production)"
  type        = string
  default     = "sandbox"
}

# -----------------------------------------------------------------------------
# Tagging
# -----------------------------------------------------------------------------

variable "client_id" {
  description = "Client identifier (e.g., devops03, pesb01)"
  type        = string
}

variable "product" {
  description = "Product name for resource tagging"
  type        = string
  default     = "otel"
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
  description = "Additional tags merged into all resources"
  type        = map(string)
  default     = {}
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

variable "kafka_exporter_port" {
  description = "Port on which the kafka-exporter Prometheus metrics endpoint is exposed"
  type        = number
  default     = 9308
}

# -----------------------------------------------------------------------------
# Consumer Applications
# -----------------------------------------------------------------------------

variable "consumer_namespace" {
  description = "Kubernetes namespace where the audit consumer pods are deployed"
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
# CloudWatch / Metrics
# -----------------------------------------------------------------------------

variable "cloudwatch_metric_namespace" {
  description = "CloudWatch metric namespace for RIAI audit consumer custom metrics"
  type        = string
  default     = "RIAI/AuditConsumers"
}

# -----------------------------------------------------------------------------
# Alarm Thresholds
# -----------------------------------------------------------------------------

variable "consumer_lag_threshold" {
  description = "Consumer group lag value that triggers the high-lag alarm"
  type        = number
  default     = 1000
}

variable "lag_alarm_evaluation_periods" {
  description = "Number of consecutive 1-minute periods the lag must exceed the threshold before alarming (default 5 = 5 minutes)"
  type        = number
  default     = 5
}

variable "pod_restart_threshold" {
  description = "Number of pod restarts within a 10-minute window that triggers the CrashLoopBackOff alarm"
  type        = number
  default     = 3
}

variable "no_consumption_evaluation_periods" {
  description = "Number of consecutive 5-minute periods with zero consumption before alarming (default 3 = 15 min)"
  type        = number
  default     = 3
}

variable "pg_error_threshold" {
  description = "PostgreSQL connection error count per 2-minute period that triggers the DB alarm"
  type        = number
  default     = 5
}

# -----------------------------------------------------------------------------
# Alerting
# -----------------------------------------------------------------------------

variable "alert_email" {
  description = "Email address to subscribe to the SNS alarm topic (leave empty to skip)"
  type        = string
  default     = ""
  sensitive   = true
}
