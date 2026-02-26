# MinIO Deployment

This module deploys [MinIO](https://min.io/) to AWS EKS using Helm.

MinIO is a high-performance, S3-compatible object storage system that can be used as:
- A local development alternative to AWS S3
- A standalone object storage solution
- A storage backend for applications like Milvus, Temporal, etc.

## Prerequisites

- EKS cluster deployed (Foundation pipeline)
- SSM parameters populated by Foundation:
  - `/${environment}/riai/eks/cluster_name`
  - `/${environment}/riai/eks/cluster_endpoint`
  - `/${environment}/riai/eks/oidc_provider_arn`
  - `/${environment}/riai/eks/oidc_provider_url`
  - `/${environment}/riai/vpc/id`
- For ALB integration (optional):
  - `/${environment}/riai/alb/https_listener_arn`
  - `/${environment}/riai/autoscaling/group_name`

## Usage

```bash
# Initialize
tofu init \
  -backend-config="bucket=your-state-bucket" \
  -backend-config="key=minio/terraform.tfstate" \
  -backend-config="region=eu-central-1"

# Plan
tofu plan -var-file="tfvars/devops03.tfvars"

# Apply
tofu apply -var-file="tfvars/devops03.tfvars"

# Destroy
tofu destroy -var-file="tfvars/devops03.tfvars"
```

## Configuration

### Basic Configuration

| Variable | Description | Default |
|----------|-------------|---------|
| `minio_namespace` | Kubernetes namespace | `minio` |
| `minio_release_name` | Helm release name | `minio` |
| `minio_mode` | Deployment mode (`standalone` or `distributed`) | `standalone` |
| `minio_replicas` | Number of replicas (distributed mode requires >= 4) | `1` |

### Storage Configuration

| Variable | Description | Default |
|----------|-------------|---------|
| `minio_storage_size` | PVC storage size | `10Gi` |
| `minio_storage_class` | Kubernetes storage class | `""` (default) |

### Credentials

| Variable | Description | Default |
|----------|-------------|---------|
| `minio_root_user` | Root username | `admin` |
| `minio_root_password` | Root password (auto-generated if empty) | `""` |
| `store_credentials_in_ssm` | Store credentials in SSM | `true` |

### ALB Integration

| Variable | Description | Default |
|----------|-------------|---------|
| `enable_alb_integration` | Enable ALB integration | `false` |
| `expose_minio_api` | Also expose API via ALB (not just Console) | `false` |
| `alb_console_listener_rule_priority` | Priority for Console listener rule | `300` |
| `alb_api_listener_rule_priority` | Priority for API listener rule | `301` |

## Outputs

| Output | Description |
|--------|-------------|
| `minio_endpoint` | Internal API endpoint |
| `minio_console_endpoint` | Internal Console endpoint |
| `minio_console_external_url` | External Console URL via ALB |
| `ssm_minio_endpoint` | SSM parameter path for endpoint |

## Accessing MinIO

### From within the cluster

```bash
# API endpoint
http://minio.minio.svc.cluster.local:9000

# Console endpoint
http://minio-console.minio.svc.cluster.local:9001
```

### Via ALB (when enabled)

```bash
# Console (Web UI)
https://{environment}.{domain}/minio-console

# API (if expose_minio_api = true)
https://{environment}.{domain}/minio
```

### Port-forward for local access

```bash
# API
kubectl port-forward svc/minio -n minio 9000:9000

# Console
kubectl port-forward svc/minio-console -n minio 9001:9001
```

Then access the console at http://localhost:9001

## ALB Integration Architecture

When `enable_alb_integration = true`:

```
Internet
    │
    ▼
┌─────────────────────────────────────────────────────────────┐
│                    Application Load Balancer                 │
│  ┌────────────────────┐    ┌─────────────────────────────┐  │
│  │ /minio-console/*   │    │ /minio-api/* (optional)     │  │
│  │ Priority: 200      │    │ Priority: 201               │  │
│  └─────────┬──────────┘    └─────────────┬───────────────┘  │
└────────────┼─────────────────────────────┼──────────────────┘
             │                             │
             ▼                             ▼
     ┌───────────────┐             ┌───────────────┐
     │ Target Group  │             │ Target Group  │
     │ (Console:9001)│             │ (API:9000)    │
     └───────┬───────┘             └───────┬───────┘
             │                             │
             ▼                             ▼
     ┌───────────────────────────────────────────┐
     │              EKS Node (NodePort)          │
     │  ┌─────────────────────────────────────┐  │
     │  │           MinIO Pod                 │  │
     │  │  ┌─────────┐    ┌────────────────┐  │  │
     │  │  │ API     │    │ Console        │  │  │
     │  │  │ :9000   │    │ :9001          │  │  │
     │  │  └─────────┘    └────────────────┘  │  │
     │  └─────────────────────────────────────┘  │
     └───────────────────────────────────────────┘
```

## SSM Parameters Created

| Parameter | Description |
|-----------|-------------|
| `/${env}/riai/minio/endpoint` | MinIO API endpoint |
| `/${env}/riai/minio/console_endpoint` | MinIO Console endpoint |
| `/${env}/riai/minio/root_user` | Root username (if `store_credentials_in_ssm = true`) |
| `/${env}/riai/minio/root_password` | Root password (if `store_credentials_in_ssm = true`) |

## Ports Reference

| Port | Service | Description |
|------|---------|-------------|
| 9000 | API | S3-compatible API for applications |
| 9001 | Console | Web UI for administration |
