# =============================================================================
# Milvus Performance Environment Configuration
# =============================================================================
# Configuration for performance/load testing environments.
# Similar to production with high availability and proper resource allocation.
# =============================================================================

# HA Configuration - Multiple replicas for performance
root_coordinator_replicas  = 2
index_coordinator_replicas = 2
query_coordinator_replicas = 2
data_coordinator_replicas  = 2
proxy_replicas             = 3
coordinator_active_standby = true

# Resource Configuration - Production sizing
root_coordinator_cpu_limit    = "2"
root_coordinator_memory_limit = "4Gi"

index_coordinator_cpu_limit    = "1"
index_coordinator_memory_limit = "1Gi"

query_coordinator_cpu_limit    = "1"
query_coordinator_memory_limit = "1Gi"

data_coordinator_cpu_limit    = "1"
data_coordinator_memory_limit = "1Gi"

proxy_cpu_limit    = "25m"
proxy_memory_limit = "320Mi"

# etcd Configuration - HA for performance
etcd_replicas     = 3
etcd_storage_size = "50Gi"

# Pulsar Configuration - Production sizing
pulsar_bookie_replicas       = 3
pulsar_bookie_cpu_request    = "10m"
pulsar_bookie_cpu_limit      = "500m"
pulsar_bookie_memory_request = "1024Mi"
pulsar_bookie_memory_limit   = "1344Mi"

pulsar_broker_replicas       = 2
pulsar_broker_cpu_request    = "25m"
pulsar_broker_cpu_limit      = "500m"
pulsar_broker_memory_request = "2432Mi"
pulsar_broker_memory_limit   = "2496Mi"

pulsar_proxy_replicas       = 2
pulsar_proxy_cpu_request    = "10m"
pulsar_proxy_cpu_limit      = "25m"
pulsar_proxy_memory_request = "1280Mi"
pulsar_proxy_memory_limit   = "1280Mi"

pulsar_zookeeper_replicas       = 3
pulsar_zookeeper_cpu_request    = "10m"
pulsar_zookeeper_cpu_limit      = "100m"
pulsar_zookeeper_memory_request = "1408Mi"
pulsar_zookeeper_memory_limit   = "1408Mi"

pulsar_autorecovery_cpu_request    = "10m"
pulsar_autorecovery_cpu_limit      = "250m"
pulsar_autorecovery_memory_request = "576Mi"
pulsar_autorecovery_memory_limit   = "576Mi"

# Streaming Node Configuration - Production
streaming_node_replicas       = 2
streaming_node_cpu_request    = "250m"
streaming_node_cpu_limit      = "250m"
streaming_node_memory_request = "704Mi"
streaming_node_memory_limit   = "896Mi"

# Core Milvus Component Resources
datanode_cpu_request    = "10m"
datanode_cpu_limit      = "100m"
datanode_memory_request = "384Mi"
datanode_memory_limit   = "768Mi"

etcd_cpu_request    = "25m"
etcd_cpu_limit      = "25m"
etcd_memory_request = "192Mi"
etcd_memory_limit   = "256Mi"

mixcoord_cpu_request    = "100m"
mixcoord_cpu_limit      = "100m"
mixcoord_memory_request = "384Mi"
mixcoord_memory_limit   = "448Mi"

proxy_cpu_request    = "10m"
proxy_memory_request = "192Mi"

querynode_cpu_request    = "10m"
querynode_cpu_limit      = "50m"
querynode_memory_request = "448Mi"
querynode_memory_limit   = "512Mi"

# ALB Integration - Enabled for performance
enable_alb_integration = true
