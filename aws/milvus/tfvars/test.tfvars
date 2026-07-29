# =============================================================================
# Milvus Test Environment Configuration
# =============================================================================
# Configuration for test/QA environments.
# Similar to sandbox with settings optimized for testing workflows.
# =============================================================================

# HA Configuration - Single replicas for test
root_coordinator_replicas  = 1
index_coordinator_replicas = 1
query_coordinator_replicas = 1
data_coordinator_replicas  = 1
proxy_replicas             = 1
coordinator_active_standby = false

# Resource Configuration - Minimal for test
root_coordinator_cpu_limit    = "0.5"
root_coordinator_memory_limit = "1Gi"

index_coordinator_cpu_limit    = "0.25"
index_coordinator_memory_limit = "256Mi"

query_coordinator_cpu_limit    = "0.25"
query_coordinator_memory_limit = "256Mi"

data_coordinator_cpu_limit    = "0.25"
data_coordinator_memory_limit = "256Mi"

proxy_cpu_limit    = "100m"
proxy_memory_limit = "320Mi"

# etcd Configuration - Single replica for test
etcd_replicas     = 1
etcd_storage_size = "10Gi"

# Pulsar Configuration - Minimal for test
pulsar_bookie_replicas       = 2
pulsar_bookie_cpu_request    = "100m"
pulsar_bookie_cpu_limit      = "500m"
pulsar_bookie_memory_request = "1024Mi"
pulsar_bookie_memory_limit   = "1344Mi"

pulsar_broker_replicas       = 1
pulsar_broker_cpu_request    = "100m"
pulsar_broker_cpu_limit      = "500m"
pulsar_broker_memory_request = "2432Mi"
pulsar_broker_memory_limit   = "2496Mi"

pulsar_proxy_replicas       = 1
pulsar_proxy_cpu_request    = "100m"
pulsar_proxy_cpu_limit      = "250m"
pulsar_proxy_memory_request = "1280Mi"
pulsar_proxy_memory_limit   = "1280Mi"

pulsar_zookeeper_replicas       = 1
pulsar_zookeeper_cpu_request    = "100m"
pulsar_zookeeper_cpu_limit      = "250m"
pulsar_zookeeper_memory_request = "1408Mi"
pulsar_zookeeper_memory_limit   = "1408Mi"

pulsar_autorecovery_cpu_request    = "100m"
pulsar_autorecovery_cpu_limit      = "250m"
pulsar_autorecovery_memory_request = "576Mi"
pulsar_autorecovery_memory_limit   = "576Mi"

# Streaming Node Configuration - Minimal
streaming_node_replicas       = 1
streaming_node_cpu_request    = "250m"
streaming_node_cpu_limit      = "500m"
streaming_node_memory_request = "704Mi"
streaming_node_memory_limit   = "896Mi"

# Core Milvus Component Resources
datanode_cpu_request    = "100m"
datanode_cpu_limit      = "250m"
datanode_memory_request = "384Mi"
datanode_memory_limit   = "768Mi"

etcd_cpu_request    = "100m"
etcd_cpu_limit      = "100m"
etcd_memory_request = "192Mi"
etcd_memory_limit   = "256Mi"

mixcoord_cpu_request    = "100m"
mixcoord_cpu_limit      = "100m"
mixcoord_memory_request = "384Mi"
mixcoord_memory_limit   = "448Mi"

proxy_cpu_request    = "100m"
proxy_memory_request = "192Mi"

querynode_cpu_request    = "100m"
querynode_cpu_limit      = "100m"
querynode_memory_request = "448Mi"
querynode_memory_limit   = "512Mi"

# Dedicated Node Group
node_group_desired_size = 3
node_group_max_size     = 3
node_group_min_size     = 3
