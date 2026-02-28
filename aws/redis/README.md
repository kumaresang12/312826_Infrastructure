# Redis Module

This module deploys Redis to AWS EKS using the Bitnami Helm chart.

## Overview

Redis is an in-memory data structure store, used as a database, cache, message broker, and queue. This module deploys Redis version **7-alpine** (lightweight Alpine-based image) to EKS.

## Features

- **Standalone or Replication Mode**: Choose between single-node or replicated setup
- **Authentication**: Password-protected access with auto-generated or custom passwords
- **Persistence**: Optional PVC-backed storage for data durability
- **SSM Integration**: Automatically stores connection details in AWS SSM Parameter Store
- **Resource Management**: Configurable CPU and memory limits

## Prerequisites

- EKS cluster deployed (Foundation module)
- SSM parameters from Foundation:
  - `/${environment}/riai/eks/cluster_name`
  - `/${environment}/riai/vpc/id`

## Usage

### Standalone Deployment

```bash
cd aws/redis
tofu init -backend-config="bucket=your-state-bucket" \
          -backend-config="key=redis/terraform.tfstate" \
          -backend-config="region=us-east-1"

tofu plan -var-file="tfvars/devops03.tfvars"
tofu apply -var-file="tfvars/devops03.tfvars"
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
| `redis_architecture` | `standalone` or `replication` | `standalone` |
| `redis_namespace` | Kubernetes namespace | `redis` |
| `redis_persistence_enabled` | Enable persistent storage | `true` |
| `redis_persistence_size` | PVC size | `8Gi` |

### Resource Configuration

```hcl
redis_master_resources = {
  requests = {
    memory = "128Mi"
    cpu    = "100m"
  }
  limits = {
    memory = "256Mi"
    cpu    = "250m"
  }
}
```

## Outputs

| Output | Description |
|--------|-------------|
| `redis_host` | Redis master service hostname |
| `redis_port` | Redis port (6379) |
| `redis_connection_url` | Full Redis URL with password |
| `redis_ssm_parameters` | SSM parameter paths |

## SSM Parameters

When `store_credentials_in_ssm = true`, the following parameters are created:

| Parameter | Type | Description |
|-----------|------|-------------|
| `/${env}/riai/redis/host` | String | Redis host |
| `/${env}/riai/redis/port` | String | Redis port |
| `/${env}/riai/redis/password` | SecureString | Redis password |
| `/${env}/riai/redis/url` | SecureString | Full connection URL |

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
