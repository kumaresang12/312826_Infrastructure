# =============================================================================
# Milvus Performance Environment Configuration
# =============================================================================
# Overprovisioned for demo/performance environments with 25x r6i.2xlarge nodes.
# CPU limits tuned so total infra limits fit within ~10 nodes.
# Memory limits kept high — memory is the critical resource for Milvus.
# =============================================================================

# HA Configuration - Single replicas for performance
root_coordinator_replicas  = 1
index_coordinator_replicas = 1
query_coordinator_replicas = 1
data_coordinator_replicas  = 1
proxy_replicas             = 1
coordinator_active_standby = false

# Resource Configuration - Tuned (r6i.2xlarge = 8 vCPU / 64 GiB)
root_coordinator_cpu_limit    = "1"
root_coordinator_memory_limit = "8Gi"

index_coordinator_cpu_limit    = "1"
index_coordinator_memory_limit = "8Gi"

query_coordinator_cpu_limit    = "1"
query_coordinator_memory_limit = "8Gi"

data_coordinator_cpu_limit    = "1"
data_coordinator_memory_limit = "8Gi"

proxy_cpu_limit    = "1"
proxy_memory_limit = "8Gi"

# etcd Configuration - Single replica for performance
etcd_replicas     = 1
etcd_storage_size = "10Gi"

# Pulsar Configuration - Tuned
pulsar_bookie_replicas       = 3
pulsar_bookie_cpu_request    = "500m"
pulsar_bookie_cpu_limit      = "1"
pulsar_bookie_memory_request = "4Gi"
pulsar_bookie_memory_limit   = "16Gi"

pulsar_broker_replicas       = 2
pulsar_broker_cpu_request    = "500m"
pulsar_broker_cpu_limit      = "1"
pulsar_broker_memory_request = "4Gi"
pulsar_broker_memory_limit   = "16Gi"

pulsar_proxy_replicas       = 2
pulsar_proxy_cpu_request    = "250m"
pulsar_proxy_cpu_limit      = "500m"
pulsar_proxy_memory_request = "1Gi"
pulsar_proxy_memory_limit   = "4Gi"

pulsar_zookeeper_replicas       = 3
pulsar_zookeeper_cpu_request    = "250m"
pulsar_zookeeper_cpu_limit      = "500m"
pulsar_zookeeper_memory_request = "1Gi"
pulsar_zookeeper_memory_limit   = "4Gi"

pulsar_autorecovery_cpu_request    = "100m"
pulsar_autorecovery_cpu_limit      = "500m"
pulsar_autorecovery_memory_request = "512Mi"
pulsar_autorecovery_memory_limit   = "2Gi"

# Streaming Node Configuration - Tuned
streaming_node_replicas       = 2
streaming_node_cpu_request    = "500m"
streaming_node_cpu_limit      = "1"
streaming_node_memory_request = "2Gi"
streaming_node_memory_limit   = "8Gi"

# Core Milvus Component Resources - Tuned
datanode_cpu_request    = "500m"
datanode_cpu_limit      = "1"
datanode_memory_request = "2Gi"
datanode_memory_limit   = "8Gi"

etcd_cpu_request    = "250m"
etcd_cpu_limit      = "500m"
etcd_memory_request = "1Gi"
etcd_memory_limit   = "4Gi"

mixcoord_cpu_request    = "500m"
mixcoord_cpu_limit      = "1"
mixcoord_memory_request = "2Gi"
mixcoord_memory_limit   = "8Gi"

proxy_cpu_request    = "500m"
proxy_memory_request = "2Gi"

querynode_cpu_request    = "500m"
querynode_cpu_limit      = "1"
querynode_memory_request = "2Gi"
querynode_memory_limit   = "8Gi"

# ALB Integration - Enabled for performance
enable_alb_integration = true

# Dedicated Node Group
node_group_instance_types = ["r6i.2xlarge"]
node_group_disk_size      = 200
node_group_desired_size   = 2
node_group_max_size       = 4
node_group_min_size       = 2
