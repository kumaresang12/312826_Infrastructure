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

proxy_cpu_limit    = "2"
proxy_memory_limit = "4Gi"

# etcd Configuration - HA for performance
etcd_replicas     = 3
etcd_storage_size = "50Gi"

# Pulsar Configuration - Production sizing
pulsar_bookie_replicas       = 3
pulsar_bookie_cpu_request    = "250m"
pulsar_bookie_cpu_limit      = "1"
pulsar_bookie_memory_request = "4Gi"
pulsar_bookie_memory_limit   = "6Gi"

pulsar_broker_replicas       = 2
pulsar_broker_cpu_request    = "250m"
pulsar_broker_cpu_limit      = "1"
pulsar_broker_memory_request = "4Gi"
pulsar_broker_memory_limit   = "6Gi"

pulsar_proxy_replicas       = 2
pulsar_proxy_cpu_request    = "0.2"
pulsar_proxy_cpu_limit      = "1"
pulsar_proxy_memory_request = "512Mi"
pulsar_proxy_memory_limit   = "2Gi"

pulsar_zookeeper_replicas       = 3
pulsar_zookeeper_cpu_request    = "0.2"
pulsar_zookeeper_memory_request = "512Mi"

pulsar_autorecovery_cpu_request    = "0.1"
pulsar_autorecovery_memory_request = "256Mi"

# Streaming Node Configuration - Production
streaming_node_replicas       = 2
streaming_node_cpu_request    = "0.1"
streaming_node_memory_request = "256Mi"

# ALB Integration - Enabled for performance
enable_alb_integration = true
