# =============================================================================
# Milvus Module - production profile
# =============================================================================
# HA coordinators + a dedicated AKS node pool for isolation.
environment_type = "production"

# HA - multiple coordinator replicas with active-standby
root_coordinator_replicas  = 2
index_coordinator_replicas = 2
query_coordinator_replicas = 2
data_coordinator_replicas  = 2
proxy_replicas             = 2
coordinator_active_standby = true

# Coordinator limits
root_coordinator_cpu_limit     = "1"
root_coordinator_memory_limit  = "2Gi"
index_coordinator_cpu_limit    = "0.5"
index_coordinator_memory_limit = "512Mi"
query_coordinator_cpu_limit    = "0.5"
query_coordinator_memory_limit = "512Mi"
data_coordinator_cpu_limit     = "0.5"
data_coordinator_memory_limit  = "512Mi"

# Proxy
proxy_cpu_limit      = "2"
proxy_memory_limit   = "8Gi"
proxy_cpu_request    = "1"
proxy_memory_request = "4Gi"

# MixCoord
mixcoord_cpu_request    = "1"
mixcoord_cpu_limit      = "2"
mixcoord_memory_request = "4Gi"
mixcoord_memory_limit   = "8Gi"

# etcd
etcd_replicas       = 3
etcd_storage_size   = "50Gi"
etcd_cpu_request    = "1"
etcd_cpu_limit      = "2"
etcd_memory_request = "4Gi"
etcd_memory_limit   = "8Gi"

# Pulsar - Bookie
pulsar_bookie_replicas       = 3
pulsar_bookie_cpu_request    = "1"
pulsar_bookie_cpu_limit      = "2"
pulsar_bookie_memory_request = "8Gi"
pulsar_bookie_memory_limit   = "16Gi"

# Pulsar - Broker
pulsar_broker_replicas       = 2
pulsar_broker_cpu_request    = "1"
pulsar_broker_cpu_limit      = "2"
pulsar_broker_memory_request = "4Gi"
pulsar_broker_memory_limit   = "8Gi"

# Pulsar - Proxy
pulsar_proxy_replicas       = 2
pulsar_proxy_cpu_request    = "500m"
pulsar_proxy_cpu_limit      = "1"
pulsar_proxy_memory_request = "4Gi"
pulsar_proxy_memory_limit   = "8Gi"

# Pulsar - Zookeeper
pulsar_zookeeper_replicas       = 3
pulsar_zookeeper_cpu_request    = "500m"
pulsar_zookeeper_cpu_limit      = "1"
pulsar_zookeeper_memory_request = "2Gi"
pulsar_zookeeper_memory_limit   = "4Gi"

# Pulsar - Autorecovery
pulsar_autorecovery_cpu_request    = "250m"
pulsar_autorecovery_cpu_limit      = "500m"
pulsar_autorecovery_memory_request = "1Gi"
pulsar_autorecovery_memory_limit   = "2Gi"

# Streaming Node
streaming_node_replicas       = 2
streaming_node_cpu_request    = "2"
streaming_node_cpu_limit      = "4"
streaming_node_memory_request = "8Gi"
streaming_node_memory_limit   = "16Gi"

# Data Node
datanode_replicas       = 2
datanode_cpu_request    = "2"
datanode_cpu_limit      = "4"
datanode_memory_request = "8Gi"
datanode_memory_limit   = "16Gi"

# Index Node
indexnode_replicas       = 2
indexnode_cpu_request    = "1"
indexnode_cpu_limit      = "2"
indexnode_memory_request = "4Gi"
indexnode_memory_limit   = "8Gi"

# Query Node
querynode_replicas       = 2
querynode_cpu_request    = "2"
querynode_cpu_limit      = "4"
querynode_memory_request = "8Gi"
querynode_memory_limit   = "16Gi"
querynode_mmap_enabled   = true
querynode_disk_size      = "200Gi"

# Dedicated node pool for production isolation.
enable_dedicated_node_pool    = true
node_pool_vm_size             = "Standard_D8s_v5"
node_pool_os_disk_size_gb     = 500
node_pool_enable_auto_scaling = true
node_pool_min_count           = 2
node_pool_max_count           = 3

# Geo-redundant storage for production.
storage_account_replication_type = "ZRS"
storage_class_sku                = "Premium_LRS"
