# =============================================================================
# Milvus Test Environment Configuration
# =============================================================================
# Configuration for test/QA environments.
# Sized per Zilliz sizing tool recommendation. See docs/milvus-sizing.md
# Cluster: 3× r6i.4xlarge (48 vCPU / 384 GiB)
# =============================================================================

# HA Configuration - Single replicas for coordinators (MixCoord handles all)
root_coordinator_replicas  = 1
index_coordinator_replicas = 1
query_coordinator_replicas = 1
data_coordinator_replicas  = 1
proxy_replicas             = 1
coordinator_active_standby = false

# Resource Configuration - Per Zilliz sizing
root_coordinator_cpu_limit    = "0.5"
root_coordinator_memory_limit = "1Gi"

index_coordinator_cpu_limit    = "0.25"
index_coordinator_memory_limit = "256Mi"

query_coordinator_cpu_limit    = "0.25"
query_coordinator_memory_limit = "256Mi"

data_coordinator_cpu_limit    = "0.25"
data_coordinator_memory_limit = "256Mi"

# Proxy - Zilliz: 2 Core / 8 GB × 1
proxy_cpu_limit    = "2"
proxy_memory_limit = "8Gi"
proxy_cpu_request    = "1"
proxy_memory_request = "4Gi"

# MixCoord - Zilliz: 2 Core / 8 GB × 1
mixcoord_cpu_request    = "1"
mixcoord_cpu_limit      = "2"
mixcoord_memory_request = "4Gi"
mixcoord_memory_limit   = "8Gi"

# etcd Configuration - Zilliz: 1 Core / 4 GB × 3
etcd_replicas     = 3
etcd_storage_size = "20Gi"
etcd_cpu_request    = "500m"
etcd_cpu_limit      = "1"
etcd_memory_request = "2Gi"
etcd_memory_limit   = "4Gi"

# Pulsar Configuration - Zilliz recommends Kafka, but using Pulsar equivalent
# Bookie - Zilliz Kafka Broker equivalent: 1 Core / 8 GB × 3
pulsar_bookie_replicas       = 3
pulsar_bookie_cpu_request    = "500m"
pulsar_bookie_cpu_limit      = "1"
pulsar_bookie_memory_request = "4Gi"
pulsar_bookie_memory_limit   = "8Gi"

# Broker - Zilliz Kafka Broker: 1 Core / 4 GB × 2
pulsar_broker_replicas       = 2
pulsar_broker_cpu_request    = "500m"
pulsar_broker_cpu_limit      = "1"
pulsar_broker_memory_request = "2Gi"
pulsar_broker_memory_limit   = "4Gi"

# Proxy - Zilliz: 0.5 Core / 4 GB × 2
pulsar_proxy_replicas       = 2
pulsar_proxy_cpu_request    = "250m"
pulsar_proxy_cpu_limit      = "500m"
pulsar_proxy_memory_request = "2Gi"
pulsar_proxy_memory_limit   = "4Gi"

# Zookeeper - Zilliz: 0.5 Core / 2 GB × 3
pulsar_zookeeper_replicas       = 3
pulsar_zookeeper_cpu_request    = "250m"
pulsar_zookeeper_cpu_limit      = "500m"
pulsar_zookeeper_memory_request = "1Gi"
pulsar_zookeeper_memory_limit   = "2Gi"

pulsar_autorecovery_cpu_request    = "100m"
pulsar_autorecovery_cpu_limit      = "250m"
pulsar_autorecovery_memory_request = "512Mi"
pulsar_autorecovery_memory_limit   = "1Gi"

# Streaming Node - Zilliz: 2 Core / 8 GB × 1
streaming_node_replicas       = 1
streaming_node_cpu_request    = "1"
streaming_node_cpu_limit      = "2"
streaming_node_memory_request = "4Gi"
streaming_node_memory_limit   = "8Gi"

# Data Node - Zilliz: 4 Core / 16 GB × 2
datanode_replicas       = 2
datanode_cpu_request    = "2"
datanode_cpu_limit      = "4"
datanode_memory_request = "8Gi"
datanode_memory_limit   = "16Gi"

# Index Node - Zilliz doesn't list separately, allocate similar to data node
indexnode_replicas       = 1
indexnode_cpu_request    = "1"
indexnode_cpu_limit      = "2"
indexnode_memory_request = "4Gi"
indexnode_memory_limit   = "8Gi"

# Query Node - Zilliz: 4 Core / 16 GB × 3
querynode_replicas       = 3
querynode_cpu_request    = "2"
querynode_cpu_limit      = "4"
querynode_memory_request = "8Gi"
querynode_memory_limit   = "16Gi"
querynode_mmap_enabled   = true
querynode_disk_size      = "250Gi"

# ALB Integration - Enabled for performance
enable_alb_integration = true

# Dedicated Node Group - Sizing: see docs/milvus-sizing.md
node_group_instance_types = ["r6i.4xlarge"]
node_group_disk_size      = 500
node_group_desired_size   = 3
node_group_max_size       = 3
node_group_min_size       = 3
