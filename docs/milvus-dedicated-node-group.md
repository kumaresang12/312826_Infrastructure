# Milvus Dedicated Node Group

## Overview

Milvus runs on a dedicated EKS node group isolated from other workloads via Kubernetes taints and node selectors. This prevents noisy-neighbor issues (compaction bursts, mmap disk usage) from affecting the rest of the cluster.

## Architecture

```
EKS Cluster
├── General Node Group (r6i.2xlarge × N)
│   ├── Keycloak, Temporal, OPA, KEDA, LiteLLM, etc.
│   └── No Milvus pods (blocked by nodeSelector)
│
└── Milvus Node Group (r6i.xlarge × 2)
    ├── Taint: dedicated=milvus:NoSchedule
    ├── Label: dedicated=milvus
    └── All Milvus components:
        ├── querynode (mmap, tiered storage)
        ├── datanode (compaction)
        ├── mixcoord, proxy, streaming node
        ├── etcd
        └── pulsar (bookie, broker, proxy, zookeeper)
```

## Configuration

### Foundation Module (node group creation)

Variables in `aws/foundation/tfvars/<env_type>.tfvars`:

| Variable | Description | Development |
|----------|-------------|-------------|
| `eks_enable_milvus_node_group` | Toggle the node group on/off | `true` |
| `eks_milvus_instance_types` | EC2 instance type | `["r6i.xlarge"]` |
| `eks_milvus_disk_size` | Disk per node (GiB) | `200` |
| `eks_milvus_desired_size` | Number of nodes | `2` |
| `eks_milvus_max_size` | Max nodes (no autoscaling) | `2` |
| `eks_milvus_min_size` | Min nodes (no autoscaling) | `2` |

### Milvus Module (pod scheduling)

Variable in `aws/milvus/tfvars/<env_type>.tfvars`:

| Variable | Description | Development |
|----------|-------------|-------------|
| `milvus_dedicated_node_group` | Enable nodeSelector + tolerations | `true` |

## Node Sizing (Development)

| Resource | Per Node | Total (2 nodes) |
|----------|----------|-----------------|
| vCPU | 4 | 8 |
| Memory | 32 GiB | 64 GiB |
| Disk | 200 GiB | 400 GiB |

### Resource Budget

| Component | CPU Request | Memory Request | Memory Limit |
|-----------|-------------|----------------|--------------|
| querynode | 1 | 8Gi | 16Gi |
| datanode | 500m | 2Gi | 8Gi |
| streaming node | 250m | 1Gi | 2Gi |
| mixcoord | 250m | 512Mi | 1Gi |
| etcd | 250m | 512Mi | 1Gi |
| proxy | 250m | 512Mi | 320Mi |
| pulsar bookie ×2 | 200m | 2Gi | 2.6Gi |
| pulsar broker | 100m | 2.4Gi | 2.4Gi |
| pulsar proxy | 100m | 1.3Gi | 1.3Gi |
| pulsar zookeeper | 100m | 1.4Gi | 1.4Gi |
| pulsar autorecovery | 100m | 576Mi | 576Mi |
| **Total** | **~3.1 vCPU** | **~20.3 GiB** | **~36.7 GiB** |

Utilization: ~39% CPU, ~32% memory (by requests). Limits are oversubscribed which is normal — not all components spike simultaneously.

## Deployment Order

1. **Apply Foundation** — creates the node group (nodes join cluster with taint, no workloads scheduled)
2. **Apply Milvus** — adds nodeSelector/tolerations, triggers rolling restart onto dedicated nodes

## Rollback

| Action | Effect |
|--------|--------|
| Set `milvus_dedicated_node_group = false` + apply Milvus | Pods move back to general nodes |
| Set `eks_enable_milvus_node_group = false` + apply Foundation | Destroys dedicated nodes |

Always rollback Milvus scheduling **before** destroying the node group, otherwise pods will be unschedulable.

## Why Dedicated Nodes?

| Problem | Solution |
|---------|----------|
| Querynode mmap fills shared 50GiB disk → DiskPressure evictions | 200 GiB dedicated disk |
| Datanode compaction OOMs at 768Mi | 8Gi limit with dedicated memory budget |
| Milvus bursts starve other services | Taint isolates resource contention |
| Pulsar bookies need stable I/O | No competing disk workloads |

## Monitoring

After deployment, verify:

```bash
# Check nodes have the label and taint
kubectl get nodes -l dedicated=milvus
kubectl describe node <node-name> | grep -A3 Taints

# Check all Milvus pods are on dedicated nodes
kubectl get pods -n milvus -o wide

# Check resource usage
kubectl top pods -n milvus
kubectl top nodes -l dedicated=milvus
```
