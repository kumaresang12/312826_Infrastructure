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
  description = "Environment type (sandbox, development, staging, production)"
  type        = string
  default     = "sandbox"
}

# Note: eks_cluster_name is now read from SSM via ssm-inputs.tf
# The variable below is kept for backward compatibility but deprecated
variable "eks_cluster_name" {
  description = "DEPRECATED: EKS Cluster name - now read from SSM. Keep empty to use SSM."
  type        = string
  default     = ""
}

# =============================================================================
# Milvus Configuration
# =============================================================================

variable "milvus_namespace" {
  description = "Kubernetes namespace for Milvus"
  type        = string
  default     = "milvus"
}

variable "milvus_release_name" {
  description = "Helm release name for Milvus"
  type        = string
  default     = "milvus"
}

variable "milvus_chart_version" {
  description = "Milvus Helm chart version"
  type        = string
  default     = "" # Empty string uses latest version
}

# =============================================================================
# S3 Configuration for Milvus Storage
# =============================================================================

variable "create_s3_bucket" {
  description = "Whether to create a new S3 bucket for Milvus storage"
  type        = bool
  default     = true
}

variable "s3_bucket_name" {
  description = "S3 bucket name for Milvus storage. If not provided, a name will be generated."
  type        = string
  default     = ""
}

variable "s3_bucket_force_destroy" {
  description = "Allow Terraform to delete the S3 bucket even if it contains objects"
  type        = bool
  default     = false
}

# =============================================================================
# S3 Authentication Method
# =============================================================================

variable "s3_use_iam_role" {
  description = "Use IAM role (IRSA) for S3 access instead of access keys. Recommended for production."
  type        = bool
  default     = true
}

variable "s3_access_key" {
  description = "S3 access key (only used if s3_use_iam_role is false)"
  type        = string
  default     = ""
  sensitive   = true
}

variable "s3_secret_key" {
  description = "S3 secret key (only used if s3_use_iam_role is false)"
  type        = string
  default     = ""
  sensitive   = true
}

# =============================================================================
# Milvus Cluster Configuration
# =============================================================================

variable "milvus_cluster_enabled" {
  description = "Enable Milvus cluster mode (distributed deployment)"
  type        = bool
  default     = true
}

variable "milvus_service_type" {
  description = "Kubernetes service type for Milvus (LoadBalancer, NodePort, ClusterIP)"
  type        = string
  default     = "ClusterIP"
}

variable "milvus_service_port" {
  description = "Milvus service port"
  type        = number
  default     = 19530
}

# =============================================================================
# Milvus HA Configuration
# =============================================================================

variable "root_coordinator_replicas" {
  description = "Number of root coordinator replicas"
  type        = number
  default     = 2
}

variable "index_coordinator_replicas" {
  description = "Number of index coordinator replicas"
  type        = number
  default     = 2
}

variable "query_coordinator_replicas" {
  description = "Number of query coordinator replicas"
  type        = number
  default     = 2
}

variable "data_coordinator_replicas" {
  description = "Number of data coordinator replicas"
  type        = number
  default     = 2
}

variable "proxy_replicas" {
  description = "Number of proxy replicas"
  type        = number
  default     = 2
}

variable "coordinator_active_standby" {
  description = "Enable active standby mode for coordinators (HA)"
  type        = bool
  default     = true
}

# =============================================================================
# Milvus Resource Configuration
# =============================================================================

variable "root_coordinator_cpu_limit" {
  description = "CPU limit for root coordinator"
  type        = string
  default     = "1"
}

variable "root_coordinator_memory_limit" {
  description = "Memory limit for root coordinator"
  type        = string
  default     = "2Gi"
}

variable "index_coordinator_cpu_limit" {
  description = "CPU limit for index coordinator"
  type        = string
  default     = "0.5"
}

variable "index_coordinator_memory_limit" {
  description = "Memory limit for index coordinator"
  type        = string
  default     = "0.5Gi"
}

variable "query_coordinator_cpu_limit" {
  description = "CPU limit for query coordinator"
  type        = string
  default     = "0.5"
}

variable "query_coordinator_memory_limit" {
  description = "Memory limit for query coordinator"
  type        = string
  default     = "0.5Gi"
}

variable "data_coordinator_cpu_limit" {
  description = "CPU limit for data coordinator"
  type        = string
  default     = "0.5"
}

variable "data_coordinator_memory_limit" {
  description = "Memory limit for data coordinator"
  type        = string
  default     = "0.5Gi"
}

variable "proxy_cpu_limit" {
  description = "CPU limit for proxy"
  type        = string
  default     = "1"
}

variable "proxy_memory_limit" {
  description = "Memory limit for proxy"
  type        = string
  default     = "2Gi"
}

# =============================================================================
# Storage Class Configuration
# =============================================================================

variable "create_storage_class" {
  description = "Whether to create gp3 storage class for Milvus etcd"
  type        = bool
  default     = true
}

variable "storage_class_name" {
  description = "Name of the storage class for Milvus etcd"
  type        = string
  default     = "ebs-gp3-sc"
}

variable "set_storage_class_default" {
  description = "Set the gp3 storage class as the default storage class"
  type        = bool
  default     = false
}

# =============================================================================
# etcd Configuration
# =============================================================================

variable "etcd_replicas" {
  description = "Number of etcd replicas"
  type        = number
  default     = 3
}

variable "etcd_image_tag" {
  description = "Milvus etcd container image tag (override chart default to patch CVEs)"
  type        = string
  default     = "3.5.30-r1"
}

variable "etcd_storage_size" {
  description = "Storage size for etcd PVC"
  type        = string
  default     = "10Gi"
}

# =============================================================================
# Pulsar Configuration
# =============================================================================

variable "pulsar_enabled" {
  description = "Enable Pulsar for message streaming"
  type        = bool
  default     = true
}

variable "pulsar_bookie_replicas" {
  description = "Number of Pulsar bookie replicas"
  type        = number
  default     = 3
}

variable "pulsar_bookie_cpu_request" {
  description = "CPU request for Pulsar bookie"
  type        = string
  default     = "0.1"
}

variable "pulsar_bookie_cpu_limit" {
  description = "CPU limit for Pulsar bookie"
  type        = string
  default     = "1"
}

variable "pulsar_bookie_memory_request" {
  description = "Memory request for Pulsar bookie"
  type        = string
  default     = "256Mi"
}

variable "pulsar_bookie_memory_limit" {
  description = "Memory limit for Pulsar bookie"
  type        = string
  default     = "2Gi"
}

variable "pulsar_broker_cpu_request" {
  description = "CPU request for Pulsar broker"
  type        = string
  default     = "0.1"
}

variable "pulsar_broker_cpu_limit" {
  description = "CPU limit for Pulsar broker"
  type        = string
  default     = "1"
}

variable "pulsar_broker_memory_request" {
  description = "Memory request for Pulsar broker"
  type        = string
  default     = "256Mi"
}

variable "pulsar_broker_memory_limit" {
  description = "Memory limit for Pulsar broker"
  type        = string
  default     = "2Gi"
}

variable "pulsar_proxy_cpu_request" {
  description = "CPU request for Pulsar proxy"
  type        = string
  default     = "0.1"
}

variable "pulsar_proxy_cpu_limit" {
  description = "CPU limit for Pulsar proxy"
  type        = string
  default     = "0.5"
}

variable "pulsar_proxy_memory_request" {
  description = "Memory request for Pulsar proxy"
  type        = string
  default     = "128Mi"
}

variable "pulsar_proxy_memory_limit" {
  description = "Memory limit for Pulsar proxy"
  type        = string
  default     = "512Mi"
}

variable "pulsar_zookeeper_replicas" {
  description = "Number of Pulsar Zookeeper replicas"
  type        = number
  default     = 3
}

variable "pulsar_zookeeper_cpu_request" {
  description = "CPU request for Pulsar Zookeeper"
  type        = string
  default     = "0.1"
}

variable "pulsar_zookeeper_memory_request" {
  description = "Memory request for Pulsar Zookeeper"
  type        = string
  default     = "256Mi"
}

variable "pulsar_autorecovery_cpu_request" {
  description = "CPU request for Pulsar autorecovery"
  type        = string
  default     = "0.1"
}

variable "pulsar_autorecovery_memory_request" {
  description = "Memory request for Pulsar autorecovery"
  type        = string
  default     = "256Mi"
}

variable "pulsar_broker_replicas" {
  description = "Number of Pulsar broker replicas"
  type        = number
  default     = 1
}

variable "pulsar_proxy_replicas" {
  description = "Number of Pulsar proxy replicas"
  type        = number
  default     = 1
}

variable "pulsarv3_enabled" {
  description = "Enable Pulsar v3 for message streaming (newer Milvus versions). Set to false when using legacy pulsar."
  type        = bool
  default     = false
}

variable "streaming_node_replicas" {
  description = "Number of streaming node replicas"
  type        = number
  default     = 1
}

variable "streaming_node_cpu_request" {
  description = "CPU request for streaming node"
  type        = string
  default     = "0.05"
}

variable "streaming_node_memory_request" {
  description = "Memory request for streaming node"
  type        = string
  default     = "128Mi"
}

variable "streaming_node_cpu_limit" {
  description = "CPU limit for streaming node"
  type        = string
  default     = "250m"
}

variable "streaming_node_memory_limit" {
  description = "Memory limit for streaming node"
  type        = string
  default     = "896Mi"
}

# =============================================================================
# Pulsar Zookeeper Limits
# =============================================================================

variable "pulsar_zookeeper_cpu_limit" {
  description = "CPU limit for Pulsar Zookeeper"
  type        = string
  default     = "250m"
}

variable "pulsar_zookeeper_memory_limit" {
  description = "Memory limit for Pulsar Zookeeper"
  type        = string
  default     = "1408Mi"
}

# =============================================================================
# Pulsar Autorecovery Limits
# =============================================================================

variable "pulsar_autorecovery_cpu_limit" {
  description = "CPU limit for Pulsar autorecovery"
  type        = string
  default     = "250m"
}

variable "pulsar_autorecovery_memory_limit" {
  description = "Memory limit for Pulsar autorecovery"
  type        = string
  default     = "576Mi"
}

# =============================================================================
# Data Node Resource Configuration
# =============================================================================

variable "datanode_cpu_request" {
  description = "CPU request for data node"
  type        = string
  default     = "50m"
}

variable "datanode_memory_request" {
  description = "Memory request for data node"
  type        = string
  default     = "384Mi"
}

variable "datanode_cpu_limit" {
  description = "CPU limit for data node"
  type        = string
  default     = "100m"
}

variable "datanode_memory_limit" {
  description = "Memory limit for data node"
  type        = string
  default     = "768Mi"
}

# =============================================================================
# etcd Resource Configuration
# =============================================================================

variable "etcd_cpu_request" {
  description = "CPU request for etcd"
  type        = string
  default     = "50m"
}

variable "etcd_memory_request" {
  description = "Memory request for etcd"
  type        = string
  default     = "192Mi"
}

variable "etcd_cpu_limit" {
  description = "CPU limit for etcd"
  type        = string
  default     = "50m"
}

variable "etcd_memory_limit" {
  description = "Memory limit for etcd"
  type        = string
  default     = "256Mi"
}

# =============================================================================
# MixCoord Resource Configuration
# =============================================================================

variable "mixcoord_cpu_request" {
  description = "CPU request for mix coordinator"
  type        = string
  default     = "100m"
}

variable "mixcoord_memory_request" {
  description = "Memory request for mix coordinator"
  type        = string
  default     = "384Mi"
}

variable "mixcoord_cpu_limit" {
  description = "CPU limit for mix coordinator"
  type        = string
  default     = "100m"
}

variable "mixcoord_memory_limit" {
  description = "Memory limit for mix coordinator"
  type        = string
  default     = "448Mi"
}

# =============================================================================
# Proxy Resource Configuration (requests)
# =============================================================================

variable "proxy_cpu_request" {
  description = "CPU request for proxy"
  type        = string
  default     = "50m"
}

variable "proxy_memory_request" {
  description = "Memory request for proxy"
  type        = string
  default     = "192Mi"
}

# =============================================================================
# Query Node Resource Configuration
# =============================================================================

variable "querynode_cpu_request" {
  description = "CPU request for query node"
  type        = string
  default     = "50m"
}

variable "querynode_memory_request" {
  description = "Memory request for query node"
  type        = string
  default     = "448Mi"
}

variable "querynode_cpu_limit" {
  description = "CPU limit for query node"
  type        = string
  default     = "50m"
}

variable "querynode_memory_limit" {
  description = "Memory limit for query node"
  type        = string
  default     = "512Mi"
}

variable "querynode_disk_size" {
  description = "Size of the querynode ephemeral-storage limit (used when mmap is enabled)"
  type        = string
  default     = "10Gi"
}

variable "querynode_mmap_enabled" {
  description = "Enable mmap for querynode to serve data from disk instead of loading all into RAM"
  type        = bool
  default     = false
}

variable "milvus_log_level" {
  description = "Milvus global log level (debug, info, warn, error, panic, fatal)"
  type        = string
  default     = "warn"
  validation {
    condition     = contains(["debug", "info", "warn", "error", "panic", "fatal"], var.milvus_log_level)
    error_message = "milvus_log_level must be one of: debug, info, warn, error, panic, fatal"
  }
}

# =============================================================================
# Worker Node Replicas
# =============================================================================

variable "querynode_replicas" {
  description = "Number of query node replicas"
  type        = number
  default     = 1
}

variable "datanode_replicas" {
  description = "Number of data node replicas"
  type        = number
  default     = 1
}

variable "indexnode_replicas" {
  description = "Number of index node replicas"
  type        = number
  default     = 1
}

variable "indexnode_cpu_request" {
  description = "CPU request for index node"
  type        = string
  default     = "50m"
}

variable "indexnode_memory_request" {
  description = "Memory request for index node"
  type        = string
  default     = "128Mi"
}

variable "indexnode_cpu_limit" {
  description = "CPU limit for index node"
  type        = string
  default     = "100m"
}

variable "indexnode_memory_limit" {
  description = "Memory limit for index node"
  type        = string
  default     = "256Mi"
}

# =============================================================================
# Dedicated Node Group Configuration
# =============================================================================

variable "node_group_instance_types" {
  description = "Instance types for the Milvus dedicated node group"
  type        = list(string)
  default     = ["r6i.xlarge"]
}

variable "node_group_disk_size" {
  description = "Disk size in GiB for Milvus node group worker nodes"
  type        = number
  default     = 200
}

variable "node_group_desired_size" {
  description = "Desired number of nodes in the Milvus node group"
  type        = number
  default     = 1
}

variable "node_group_max_size" {
  description = "Maximum number of nodes in the Milvus node group"
  type        = number
  default     = 2
}

variable "node_group_min_size" {
  description = "Minimum number of nodes in the Milvus node group"
  type        = number
  default     = 1
}

# =============================================================================
# ALB Integration (optional)
# =============================================================================

variable "enable_alb_integration" {
  description = "Enable ALB integration for Milvus service"
  type        = bool
  default     = false
}

variable "alb_https_listener_arn" {
  description = "ARN of the ALB HTTPS listener to add the Milvus rule"
  type        = string
  default     = ""
}

variable "autoscaling_group_name" {
  description = "Name of the EKS node group autoscaling group for target group attachment"
  type        = string
  default     = ""
}

variable "vpc_id" {
  description = "VPC ID where the target group will be created"
  type        = string
  default     = ""
}

variable "alb_listener_rule_priority" {
  description = "Priority for the Milvus ALB listener rule"
  type        = number
  default     = 120
}

# =============================================================================
# Tagging Configuration
# =============================================================================

variable "client_id" {
  description = "Client identifier (e.g., devops18, pesb01)"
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

# =============================================================================
# Dynamic URL Configuration
# =============================================================================
# These variables enable dynamic URL construction for Milvus.
# URLs are derived using the pattern: https://{environment_name}.{domain_name}/milvus
# Example: https://devops18.app-coe.com/milvus
# =============================================================================

variable "domain_name" {
  description = "Base domain name for URL construction. If not provided, reads from SSM."
  type        = string
  default     = ""
}

variable "use_ssm_domain" {
  description = "Whether to read domain_name from SSM Parameter Store"
  type        = bool
  default     = true
}

variable "enable_https" {
  description = "Whether to use HTTPS for derived URLs"
  type        = bool
  default     = true
}

# =============================================================================
# Milvus Backup Tool Configuration
# =============================================================================
# Deploys the official milvus-backup tool (https://github.com/zilliztech/milvus-backup)
# in server mode alongside Milvus for on-demand and scheduled logical backups.
# Backups are stored in a per-environment S3 bucket shared across databases.
# =============================================================================

variable "enable_milvus_backup" {
  description = "Enable deployment of the milvus-backup tool (dedicated namespace, IRSA, S3 bucket, CronJob)."
  type        = bool
  default     = false
}

variable "milvus_backup_namespace" {
  description = "Kubernetes namespace for the milvus-backup tool. Isolated from the Milvus runtime namespace."
  type        = string
  default     = "milvus-backup"
}

variable "milvus_backup_release_name" {
  description = "Name used for the milvus-backup Deployment, Service, ServiceAccount and ConfigMap."
  type        = string
  default     = "milvus-backup"
}

variable "milvus_backup_image" {
  description = "Container image (with tag) for the milvus-backup tool."
  type        = string
  default     = "milvusdb/milvus-backup:v0.5.15"
}

variable "milvus_backup_service_port" {
  description = "Port exposed by the milvus-backup REST API server."
  type        = number
  default     = 8080
}

variable "milvus_backup_replicas" {
  description = "Number of milvus-backup server replicas. 1 is sufficient because the tool is stateless (state persisted in S3)."
  type        = number
  default     = 1
}

variable "milvus_backup_revision_history_limit" {
  description = "Number of old ReplicaSets to keep for rollback. Lower values reduce namespace clutter."
  type        = number
  default     = 3
}

variable "milvus_backup_cpu_request" {
  description = "CPU request for the milvus-backup server pod."
  type        = string
  default     = "500m"
}

variable "milvus_backup_cpu_limit" {
  description = "CPU limit for the milvus-backup server pod."
  type        = string
  default     = "2"
}

variable "milvus_backup_memory_request" {
  description = "Memory request for the milvus-backup server pod."
  type        = string
  default     = "1Gi"
}

variable "milvus_backup_memory_limit" {
  description = "Memory limit for the milvus-backup server pod."
  type        = string
  default     = "4Gi"
}

# -----------------------------------------------------------------------------
# Backup S3 Bucket (per-environment, multi-DB via prefix)
# -----------------------------------------------------------------------------
variable "create_milvus_backup_s3_bucket" {
  description = "Create a per-environment database backup S3 bucket. Set to false to reuse an existing bucket."
  type        = bool
  default     = true
}

variable "milvus_backup_s3_bucket_name" {
  description = "Explicit backup S3 bucket name. Leave empty to auto-generate as <environment_name>-<client_id>-database-backup-s3."
  type        = string
  default     = ""
}

variable "milvus_backup_s3_prefix" {
  description = "Root prefix inside the backup bucket for Milvus artefacts. Enables future co-tenancy with Memgraph/Aurora backups."
  type        = string
  default     = "milvus"
}

variable "milvus_backup_s3_force_destroy" {
  description = "Allow Terraform to delete the backup bucket even if it contains objects. Set true only in ephemeral envs."
  type        = bool
  default     = false
}

variable "milvus_backup_retention_days" {
  description = "Retention period in days for backup objects. S3 lifecycle expires objects older than this. Override per env."
  type        = number
  default     = 7
}

# -----------------------------------------------------------------------------
# Scheduled Backups (CronJob)
# -----------------------------------------------------------------------------
variable "milvus_backup_cron_enabled" {
  description = "Deploy a Kubernetes CronJob that triggers milvus-backup on a schedule via the REST API."
  type        = bool
  default     = true
}

variable "milvus_backup_cron_schedule" {
  description = "Cron schedule (UTC) for automated backups. Default: nightly at 02:00 UTC."
  type        = string
  default     = "0 2 * * *"
}

variable "milvus_backup_cron_history_success" {
  description = "Number of successful CronJob executions to retain in the API."
  type        = number
  default     = 3
}

variable "milvus_backup_cron_history_failure" {
  description = "Number of failed CronJob executions to retain in the API for debugging."
  type        = number
  default     = 3
}
