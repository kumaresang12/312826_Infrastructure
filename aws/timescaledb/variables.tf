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
  description = "Environment type (sandbox, development, staging, production)"
  type        = string
  default     = "sandbox"
}

# =============================================================================
# TimescaleDB Configuration
# =============================================================================

variable "timescaledb_namespace" {
  description = "Kubernetes namespace for TimescaleDB"
  type        = string
  default     = "timescaledb"
}

variable "timescaledb_service_port" {
  description = "TimescaleDB service port"
  type        = number
  default     = 5432
}

variable "timescaledb_image" {
  description = "TimescaleDB Docker image"
  type        = string
  default     = "timescale/timescaledb-ha:pg17"
}

variable "timescaledb_database_name" {
  description = "Name of the default database to create"
  type        = string
  default     = "timescaledb"
}

# =============================================================================
# TimescaleDB Resource Configuration
# =============================================================================

variable "timescaledb_replicas" {
  description = "Number of TimescaleDB replicas"
  type        = number
  default     = 1
}

variable "timescaledb_cpu_request" {
  description = "CPU request for TimescaleDB pods"
  type        = string
  default     = "500m"
}

variable "timescaledb_cpu_limit" {
  description = "CPU limit for TimescaleDB pods"
  type        = string
  default     = "2"
}

variable "timescaledb_memory_request" {
  description = "Memory request for TimescaleDB pods"
  type        = string
  default     = "1Gi"
}

variable "timescaledb_memory_limit" {
  description = "Memory limit for TimescaleDB pods"
  type        = string
  default     = "2Gi"
}

variable "timescaledb_storage_size" {
  description = "Persistent volume size for TimescaleDB data"
  type        = string
  default     = "10Gi"
}

variable "timescaledb_storage_class" {
  description = "Kubernetes storage class for the PVC (empty string uses cluster default)"
  type        = string
  default     = "ebs-gp3-sc"
}

# =============================================================================
# PostgreSQL Configuration
# =============================================================================

variable "timescaledb_max_connections" {
  description = "Maximum number of PostgreSQL connections"
  type        = number
  default     = 100
}

variable "timescaledb_shared_buffers" {
  description = "PostgreSQL shared_buffers setting"
  type        = string
  default     = "256MB"
}

variable "timescaledb_work_mem" {
  description = "PostgreSQL work_mem setting"
  type        = string
  default     = "16MB"
}

variable "timescaledb_maintenance_work_mem" {
  description = "PostgreSQL maintenance_work_mem setting"
  type        = string
  default     = "512MB"
}

variable "timescaledb_effective_cache_size" {
  description = "PostgreSQL effective_cache_size setting"
  type        = string
  default     = "1GB"
}

# =============================================================================
# Tagging Configuration
# =============================================================================

variable "client_id" {
  description = "Client identifier (e.g., devops03, pesb01)"
  type        = string
}

variable "product" {
  description = "Product name for resource tagging (e.g., common, tools, connectors)"
  type        = string
  default     = "common"
}

variable "owner" {
  description = "Owner team for resource tagging (e.g., SRE, PE)"
  type        = string
  default     = "SRE"
}

variable "managed_by" {
  description = "Team managing this infrastructure (optional, defaults to 'SRE IAC DevOps')"
  type        = string
  default     = "SRE IAC DevOps"
}

variable "tags" {
  description = "Additional tags to apply to resources (merged with common_tags)"
  type        = map(string)
  default     = {}
}
