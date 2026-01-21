# =============================================================================
# Devops03 Environment Configuration for Milvus
# =============================================================================

# AWS Configuration
eks_cluster_name = "eks-devops03-sb-01"
aws_region       = "us-east-1"
environment      = "sb"

# Milvus Configuration
milvus_namespace    = "milvus"
milvus_release_name = "milvus"

# S3 Configuration
create_s3_bucket        = true
s3_bucket_force_destroy = false
s3_use_iam_role         = true

# Cluster Configuration
milvus_cluster_enabled = true
milvus_service_type    = "ClusterIP"
milvus_service_port    = 19530

# HA Configuration - can be reduced for dev environment
root_coordinator_replicas  = 1
index_coordinator_replicas = 1
query_coordinator_replicas = 1
data_coordinator_replicas  = 1
proxy_replicas             = 1
coordinator_active_standby = false

# Storage Configuration
create_storage_class      = true
storage_class_name        = "ebs-gp3-sc"
set_storage_class_default = true

# etcd Configuration (reduced for single node)
etcd_replicas     = 1
etcd_storage_size = "10Gi"

# Pulsar Configuration
pulsar_enabled = true

# Pulsar Resource Configuration (minimal for single-node cluster)
pulsar_bookie_replicas       = 2
pulsar_bookie_cpu_request    = "0.05"
pulsar_bookie_cpu_limit      = "0.25"
pulsar_bookie_memory_request = "256Mi"
pulsar_bookie_memory_limit   = "768Mi"

pulsar_broker_replicas       = 1
pulsar_broker_cpu_request    = "0.05"
pulsar_broker_cpu_limit      = "0.25"
pulsar_broker_memory_request = "512Mi"
pulsar_broker_memory_limit   = "1Gi"

pulsar_proxy_replicas       = 1
pulsar_proxy_cpu_request    = "0.02"
pulsar_proxy_cpu_limit      = "0.1"
pulsar_proxy_memory_request = "1024Mi"
pulsar_proxy_memory_limit   = "2048Mi"

pulsar_zookeeper_replicas       = 1
pulsar_zookeeper_cpu_request    = "0.02"
pulsar_zookeeper_memory_request = "128Mi"

pulsar_autorecovery_cpu_request    = "0.02"
pulsar_autorecovery_memory_request = "64Mi"

# Disable Pulsar v3 (use legacy pulsar only for single-node)
pulsarv3_enabled = false

# Streaming Node Configuration (minimal)
streaming_node_replicas       = 1
streaming_node_cpu_request    = "0.02"
streaming_node_memory_request = "64Mi"

# Tags
tags = {
  Application = "milvus"
  Environment = "devops03"
  ManagedBy   = "terraform"
}
