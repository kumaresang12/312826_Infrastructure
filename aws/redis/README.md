# Redis Module

This module deploys Redis to AWS EKS using Kubernetes manifests (like Keycloak pattern).

## Overview

Redis is an in-memory data structure store, used as a database, cache, message broker, and queue. This module deploys Redis to EKS using **Kubernetes manifests** with the official **redis:7-alpine** image (lightweight Alpine-based).

## Features

- **Standalone Mode**: Single-node Redis deployment
- **Authentication**: Password-protected access with auto-generated or custom passwords
- **Persistence**: PVC-backed storage for data durability with AOF (Append Only File)
- **SSM Integration**: Automatically stores connection details in AWS SSM Parameter Store
- **Resource Management**: Configurable CPU and memory limits
- **Security Hardened**: 
  - Run as non-root user (UID 999)
  - Read-only root filesystem
  - Dropped capabilities (ALL)
  - Protected mode enabled
- **NetworkPolicy**: Restricts access to namespaces with label `app.kubernetes.io/part-of=reinvention-ai`
- **Memory Management**: Configurable maxmemory with LRU eviction policy

## Configuration Source

This module uses Kubernetes manifests based on the project's infrastructure:
- `redis-config/configmap.yaml` - Redis configuration
- `redis-config/statefulset.yaml` - StatefulSet with security context and probes
- `redis-config/network-policy.yaml` - Network restrictions
- `redis-config/service.yaml` - ClusterIP and Headless services
- `redis-config/secret.yaml` - Redis password secret
- `redis-config/namespace.yaml` - Namespace definition

## Prerequisites

- EKS cluster deployed (Foundation module)
- SSM parameters from Foundation:
  - `/${environment}/riai/eks/cluster_name`

## Usage

### Standalone Deployment

```bash
cd aws/redis
tofu init -backend-config="bucket=your-state-bucket" \
          -backend-config="key=redis/terraform.tfstate" \
          -backend-config="region=us-east-1"

tofu plan  -var-file="tfvars/base.tfvars" -var-file="tfvars/development.tfvars"
tofu apply -var-file="tfvars/base.tfvars" -var-file="tfvars/development.tfvars"
```

### Via GitHub Actions

```bash
# Plan
gh workflow run "OT Redis AWS Deployment" \
  -f environment=devops03 \
  -f stage=plan

# Apply
gh workflow run "OT Redis AWS Deployment" \
  -f environment=devops03 \
  -f stage=apply
```

## Configuration

### Basic Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `redis_image_tag` | Redis Docker image tag | `7-alpine` |
| `redis_namespace` | Kubernetes namespace | `redis` |
| `redis_persistence_enabled` | Enable persistent storage | `true` |
| `redis_persistence_size` | PVC size | `5Gi` |

**Note**: This module uses a custom Helm chart with the official `redis:7-alpine` image. Replication mode is not supported; use standalone only.

### Redis Configuration (from project configmap.yaml)

| Variable | Description | Default |
|----------|-------------|---------|
| `redis_maxmemory` | Maximum memory limit | `256mb` |
| `redis_maxmemory_policy` | Eviction policy | `allkeys-lru` |
| `redis_appendonly` | Enable AOF persistence | `true` |
| `redis_appendfsync` | AOF fsync policy | `everysec` |
| `redis_tcp_keepalive` | TCP keepalive (seconds) | `300` |
| `redis_loglevel` | Log verbosity | `notice` |

### Security Configuration (from project statefulset.yaml)

| Variable | Description | Default |
|----------|-------------|---------|
| `redis_readonly_rootfs` | Read-only root filesystem | `true` |
| `redis_network_policy_enabled` | Enable NetworkPolicy | `true` |

### Resource Configuration (from project statefulset.yaml)

```hcl
redis_master_resources = {
  requests = {
    memory = "128Mi"
    cpu    = "100m"
  }
  limits = {
    memory = "512Mi"
    cpu    = "500m"
  }
}
```

## Outputs

| Output | Description |
|--------|-------------|
| `redis_host` | Redis master service hostname |
| `redis_headless_host` | Redis headless service (StatefulSet discovery) |
| `redis_port` | Redis port (6379) |
| `redis_connection_url` | Full Redis URL with password |
| `redis_config` | Redis configuration settings |
| `redis_security` | Security settings summary |
| `redis_ssm_parameters` | SSM parameter paths |

## SSM Parameters

When `store_credentials_in_ssm = true`, the following parameters are created:

| Parameter | Type | Description |
|-----------|------|-------------|
| `/${env}/riai/redis/host` | String | Redis host |
| `/${env}/riai/redis/headless_host` | String | Headless service host |
| `/${env}/riai/redis/port` | String | Redis port |
| `/${env}/riai/redis/password` | SecureString | Redis password |
| `/${env}/riai/redis/url` | SecureString | Full connection URL |
| `/${env}/riai/redis/namespace` | String | Kubernetes namespace |

## Connecting to Redis

### From within the cluster

```bash
# Using redis-cli
kubectl run redis-client --rm -it --image=redis:7-alpine -- \
  redis-cli -h redis-master.redis.svc.cluster.local -a <password>

# Using environment variables from SSM
REDIS_URL=$(aws ssm get-parameter --name "/${ENV}/riai/redis/url" --with-decryption --query 'Parameter.Value' --output text)
```

### Application Configuration

```yaml
# Kubernetes Secret from SSM
apiVersion: v1
kind: Secret
metadata:
  name: redis-credentials
type: Opaque
stringData:
  REDIS_HOST: redis-master.redis.svc.cluster.local
  REDIS_PORT: "6379"
  REDIS_PASSWORD: <from-ssm>
```

## Architecture Options

### Standalone (Default)

Single Redis instance. Suitable for development and non-critical workloads.

```hcl
redis_architecture = "standalone"
```

### Replication

Master with read replicas. Suitable for production workloads requiring high availability.

```hcl
redis_architecture  = "replication"
redis_replica_count = 2
```

## Security Features

This module implements security best practices from the project manifests:

- **Pod Security Context**: `fsGroup=1000`, `runAsUser=1000`
- **Container Security Context**:
  - `runAsNonRoot: true`
  - `allowPrivilegeEscalation: false`
  - `readOnlyRootFilesystem: true`
  - `capabilities.drop: ["ALL"]`
- **Network Policy**: Only allows ingress from namespaces labeled `app.kubernetes.io/part-of=reinvention-ai`

## Troubleshooting

### Check Pod Status

```bash
kubectl get pods -n redis
kubectl describe pod redis-master-0 -n redis
```

### View Logs

```bash
kubectl logs redis-master-0 -n redis
```

### Test Connectivity

```bash
kubectl exec -it redis-master-0 -n redis -- redis-cli ping
# Expected: PONG
```
