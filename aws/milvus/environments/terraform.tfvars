# =============================================================================
# AWS Configuration
# =============================================================================

eks_cluster_name = "eks-devops03-sb-01"
aws_region       = "us-east-1"
environment      = "dev"

# =============================================================================
# Milvus Configuration
# =============================================================================

milvus_namespace    = "milvus"
milvus_release_name = "milvus"
# milvus_chart_version = ""  # Leave empty for latest version

# =============================================================================
# S3 Configuration
# =============================================================================

# Set to true to create a new S3 bucket, false to use an existing one
create_s3_bucket = true
# s3_bucket_name = ""  # Leave empty to auto-generate a unique name

# S3 bucket will retain objects on terraform destroy by default
s3_bucket_force_destroy = false

# =============================================================================
# S3 Authentication
# =============================================================================

# Recommended: Use IAM role (IRSA) for S3 access
s3_use_iam_role = true

# Only set these if s3_use_iam_role = false
# s3_access_key = ""  # Pass via TF_VAR_s3_access_key
# s3_secret_key = ""  # Pass via TF_VAR_s3_secret_key

# =============================================================================
# Milvus Cluster Configuration
# =============================================================================

milvus_cluster_enabled = true
milvus_service_type    = "ClusterIP"
milvus_service_port    = 19530

# =============================================================================
# HA Configuration
# =============================================================================

root_coordinator_replicas  = 2
index_coordinator_replicas = 2
query_coordinator_replicas = 2
data_coordinator_replicas  = 2
proxy_replicas             = 2
coordinator_active_standby = true

# =============================================================================
# Resource Configuration
# =============================================================================

root_coordinator_cpu_limit    = "1"
root_coordinator_memory_limit = "2Gi"

index_coordinator_cpu_limit    = "0.5"
index_coordinator_memory_limit = "0.5Gi"

query_coordinator_cpu_limit    = "0.5"
query_coordinator_memory_limit = "0.5Gi"

data_coordinator_cpu_limit    = "0.5"
data_coordinator_memory_limit = "0.5Gi"

proxy_cpu_limit    = "1"
proxy_memory_limit = "2Gi"

# =============================================================================
# Storage Configuration
# =============================================================================

create_storage_class      = true
storage_class_name        = "ebs-gp3-sc"
set_storage_class_default = true

# =============================================================================
# etcd Configuration
# =============================================================================

etcd_replicas     = 3
etcd_storage_size = "10Gi"

# =============================================================================
# Pulsar Configuration
# =============================================================================

pulsar_enabled = true

# =============================================================================
# ALB Integration (optional)
# =============================================================================

enable_alb_integration = false
# alb_https_listener_arn     = ""
# autoscaling_group_name     = ""
# vpc_id                     = ""
# alb_listener_rule_priority = 120

# =============================================================================
# Tags
# =============================================================================

tags = {
  Application = "milvus"
  ManagedBy   = "terraform"
}
