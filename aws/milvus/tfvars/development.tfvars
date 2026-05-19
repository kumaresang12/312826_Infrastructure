# =============================================================================
# Milvus Development Environment Configuration
# =============================================================================
# Configuration for development environments.
# Similar to sandbox with minimal resources for development workflows.
# =============================================================================

# HA Configuration - Single replicas for development
root_coordinator_replicas  = 1
index_coordinator_replicas = 1
query_coordinator_replicas = 1
data_coordinator_replicas  = 1
proxy_replicas             = 1
coordinator_active_standby = false

# Resource Configuration - Minimal for development
root_coordinator_cpu_limit    = "0.5"
root_coordinator_memory_limit = "1Gi"

index_coordinator_cpu_limit    = "0.25"
index_coordinator_memory_limit = "256Mi"

query_coordinator_cpu_limit    = "0.25"
query_coordinator_memory_limit = "256Mi"

data_coordinator_cpu_limit    = "0.25"
data_coordinator_memory_limit = "256Mi"

proxy_cpu_limit    = "500m"
proxy_memory_limit = "1Gi"

# etcd Configuration - Single replica for development
etcd_replicas     = 1
etcd_storage_size = "10Gi"

# Pulsar Configuration
pulsar_bookie_replicas       = 2
pulsar_bookie_cpu_request    = "250m"
pulsar_bookie_cpu_limit      = "500m"
pulsar_bookie_memory_request = "1536Mi"
pulsar_bookie_memory_limit   = "2Gi"

pulsar_broker_replicas       = 1
pulsar_broker_cpu_request    = "250m"
pulsar_broker_cpu_limit      = "500m"
pulsar_broker_memory_request = "2Gi"
pulsar_broker_memory_limit   = "4Gi"

pulsar_proxy_replicas       = 1
pulsar_proxy_cpu_request    = "100m"
pulsar_proxy_cpu_limit      = "500m"
pulsar_proxy_memory_request = "1Gi"
pulsar_proxy_memory_limit   = "2Gi"

pulsar_zookeeper_replicas       = 1
pulsar_zookeeper_cpu_request    = "100m"
pulsar_zookeeper_cpu_limit      = "250m"
pulsar_zookeeper_memory_request = "1Gi"
pulsar_zookeeper_memory_limit   = "2Gi"

pulsar_autorecovery_cpu_request    = "100m"
pulsar_autorecovery_cpu_limit      = "250m"
pulsar_autorecovery_memory_request = "576Mi"
pulsar_autorecovery_memory_limit   = "576Mi"

# Streaming Node Configuration
streaming_node_replicas       = 1
streaming_node_cpu_request    = "250m"
streaming_node_cpu_limit      = "500m"
streaming_node_memory_request = "1Gi"
streaming_node_memory_limit   = "2Gi"

# Core Milvus Component Resources
datanode_cpu_request    = "500m"
datanode_cpu_limit      = "1"
datanode_memory_request = "2Gi"
datanode_memory_limit   = "8Gi"

etcd_cpu_request    = "250m"
etcd_cpu_limit      = "500m"
etcd_memory_request = "512Mi"
etcd_memory_limit   = "2Gi"

mixcoord_cpu_request    = "250m"
mixcoord_cpu_limit      = "500m"
mixcoord_memory_request = "512Mi"
mixcoord_memory_limit   = "1Gi"

proxy_cpu_request    = "250m"
proxy_memory_request = "512Mi"

querynode_cpu_request    = "1"
querynode_cpu_limit      = "2"
querynode_memory_request = "8Gi"
querynode_memory_limit   = "16Gi"
querynode_mmap_enabled   = true
querynode_disk_size      = "100Gi"

# Dedicated Node Group
node_group_instance_types = ["r6i.xlarge"]
node_group_disk_size      = 200
node_group_desired_size   = 2
node_group_max_size       = 2
node_group_min_size       = 2
