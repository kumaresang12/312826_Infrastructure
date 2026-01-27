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

proxy_cpu_limit    = "0.5"
proxy_memory_limit = "1Gi"

# etcd Configuration - Single replica for development
etcd_replicas     = 1
etcd_storage_size = "10Gi"

# Pulsar Configuration - Minimal for development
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

# Streaming Node Configuration - Minimal
streaming_node_replicas       = 1
streaming_node_cpu_request    = "0.02"
streaming_node_memory_request = "64Mi"
