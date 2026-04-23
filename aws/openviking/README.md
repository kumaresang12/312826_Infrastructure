# OpenViking Deployment on AWS EKS

This module deploys [OpenViking](https://github.com/volcengine/OpenViking) vector database server on Amazon EKS using the official Helm chart.

## Overview

OpenViking is a high-performance vector database that supports:
- Dense and sparse vector search
- Multimodal embeddings (text, images)
- RocksDB-based persistence
- RESTful API interface

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                       EKS Cluster                           │
│  ┌───────────────────────────────────────────────────────┐ │
│  │               OpenViking Namespace                     │ │
│  │  ┌─────────────────────────────────────────────────┐  │ │
│  │  │           OpenViking Pod                        │  │ │
│  │  │  ┌─────────────────┐  ┌─────────────────────┐  │  │ │
│  │  │  │   OpenViking    │  │    RocksDB PVC      │  │  │ │
│  │  │  │   Container     │──│    (EBS gp3)        │  │  │ │
│  │  │  │   Port: 1933    │  │    Persistent Data  │  │  │ │
│  │  │  └─────────────────┘  └─────────────────────┘  │  │ │
│  │  └─────────────────────────────────────────────────┘  │ │
│  │                                                       │ │
│  │  ┌─────────────────────────────────────────────────┐  │ │
│  │  │    ClusterIP Service (openviking:1933)          │  │ │
│  │  └─────────────────────────────────────────────────┘  │ │
│  └───────────────────────────────────────────────────────┘ │
└─────────────────────────────────────────────────────────────┘
```

## Prerequisites

- EKS cluster deployed via the EKS pipeline
- SSM parameters populated from EKS deployment:
  - `/{env}/riai/eks/cluster_name`
  - `/{env}/riai/eks/cluster_endpoint`
  - `/{env}/riai/eks/oidc_provider_arn`
  - `/{env}/riai/eks/oidc_provider_url`
  - `/{env}/riai/vpc/id`
- EBS CSI driver installed on the cluster
- Storage class `ebs-gp3-sc` available in the cluster
- (Optional) ALB and autoscaling SSM parameters for production

## Usage

### Via GitHub Actions Workflow

```yaml
# Trigger the workflow manually or via workflow_call
uses: ./.github/workflows/ot_openviking_aws_deployment.yml
with:
  environment: devops03
  stage: plan  # or apply, destroy
```

### Local Development

```bash
cd aws/openviking

# Initialize
tofu init \
  -backend-config="bucket=your-state-bucket" \
  -backend-config="key=openviking/devops03/terraform.tfstate" \
  -backend-config="region=eu-west-1"

# Plan
tofu plan \
  -var-file="tfvars/base.tfvars" \
  -var-file="tfvars/sandbox.tfvars" \
  -var="environment_name=devops03" \
  -var="aws_region=eu-west-1" \
  -var="client_id=devops03"

# Apply
tofu apply \
  -var-file="tfvars/base.tfvars" \
  -var-file="tfvars/sandbox.tfvars" \
  -var="environment_name=devops03" \
  -var="aws_region=eu-west-1" \
  -var="client_id=devops03"
```

## Configuration

### Environment Types

Configuration is layered using tfvars files:

| Environment Type | File | Description |
|-----------------|------|-------------|
| Base | `tfvars/base.tfvars` | Shared defaults for all environments |
| Sandbox | `tfvars/sandbox.tfvars` | Minimal resources for dev/test |
| Development | `tfvars/development.tfvars` | Development environments |
| Test | `tfvars/test.tfvars` | Test environments |
| Performance | `tfvars/performance.tfvars` | Performance testing |
| Production | `tfvars/production.tfvars` | Production with ALB integration |

### Key Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `openviking_namespace` | Kubernetes namespace | `openviking` |
| `openviking_service_port` | Service port | `1933` |
| `replica_count` | Number of replicas | `1` |
| `persistence_enabled` | Enable RocksDB persistence | `true` |
| `persistence_size` | PVC size for RocksDB | `20Gi` |
| `cpu_limit` | CPU limit | `2` |
| `memory_limit` | Memory limit | `4Gi` |

### API Keys Configuration

API keys can be configured in three ways:

1. **Via Variables** (not recommended for production):
   ```hcl
   root_api_key      = "your-key"
   embedding_api_key = "your-key"
   vlm_api_key       = "your-key"
   ```

2. **Via SSM Parameter Store** (recommended):
   ```hcl
   use_secrets_from_ssm = true
   ```
   Create SSM parameters:
   - `/{env}/riai/openviking/root_api_key`
   - `/{env}/riai/openviking/embedding_api_key`
   - `/{env}/riai/openviking/vlm_api_key`

3. **Via External Secrets** (advanced):
   Configure `extra_env_from_secrets` to reference external secret managers.

## Outputs

The module writes the following SSM parameters:

| Parameter | Description |
|-----------|-------------|
| `/{env}/riai/openviking/namespace` | Kubernetes namespace |
| `/{env}/riai/openviking/endpoint` | Internal service endpoint |
| `/{env}/riai/openviking/host` | Internal service host |
| `/{env}/riai/openviking/port` | Service port |
| `/{env}/riai/openviking/external_url` | External URL (if domain configured) |
| `/{env}/riai/openviking/helm_version` | Deployed Helm chart version |
| `/{env}/riai/openviking/helm_status` | Helm release status |

## Connecting to OpenViking

### From within the cluster

```python
import requests

# Using internal service endpoint
url = "http://openviking.openviking.svc.cluster.local:1933"

# Health check
response = requests.get(f"{url}/health")
print(response.json())

# Create a collection
response = requests.post(f"{url}/api/v1/collections", json={
    "name": "my_collection",
    "dimension": 768
})
```

### From external applications

If ALB integration is enabled, use the external URL from SSM:
```bash
aws ssm get-parameter --name "/{env}/riai/openviking/external_url" --query "Parameter.Value" --output text
```

## Persistence

OpenViking uses RocksDB for data persistence. Important notes:

- **Single Writer**: RocksDB requires a single writer, so `replica_count` should be `1`
- **Recreate Strategy**: The deployment uses `Recreate` strategy to prevent data corruption
- **PVC Retention**: PVCs are not automatically deleted on helm uninstall
- **Backup**: Consider enabling EBS snapshots for data protection

## Troubleshooting

### Check pod status
```bash
kubectl get pods -n openviking
kubectl describe pod -n openviking -l app.kubernetes.io/name=openviking
```

### View logs
```bash
kubectl logs -n openviking -l app.kubernetes.io/name=openviking -f
```

### Check PVC
```bash
kubectl get pvc -n openviking
kubectl describe pvc -n openviking openviking-data
```

## Related Documentation

- [OpenViking GitHub](https://github.com/volcengine/OpenViking)
- [OpenViking Helm Chart](https://github.com/volcengine/OpenViking/tree/main/deploy/helm)
- [Milvus Module](../milvus/README.md) - Similar vector database deployment
