# TimescaleDB on AWS EKS

Deploys TimescaleDB to an EKS cluster using OpenTofu and Kubernetes manifests.

## Overview

This module deploys a TimescaleDB instance (PostgreSQL with the TimescaleDB extension) on Kubernetes using a StatefulSet with persistent storage. Credentials are automatically generated and stored in AWS SSM Parameter Store for downstream applications.

## Architecture

- **StatefulSet** with PersistentVolumeClaim for durable data storage
- **ClusterIP Service** for internal cluster access
- **Auto-generated credentials** stored in SSM Parameter Store
- **ConfigMap** for PostgreSQL tuning parameters

## Prerequisites

- EKS cluster deployed (reads cluster info from SSM)
- `ebs-gp3-sc` StorageClass available in the cluster (or override via `timescaledb_storage_class`)

## SSM Parameter Dependencies (Inputs)

| Parameter | Source |
|-----------|--------|
| `/{env}/riai/eks/cluster_name` | EKS pipeline |
| `/{env}/riai/eks/cluster_endpoint` | EKS pipeline |

## SSM Parameter Outputs

| Parameter | Type | Description |
|-----------|------|-------------|
| `/{env}/riai/timescaledb/namespace` | String | Kubernetes namespace |
| `/{env}/riai/timescaledb/endpoint` | String | Service endpoint (host:port) |
| `/{env}/riai/timescaledb/host` | String | Service host |
| `/{env}/riai/timescaledb/port` | String | Service port |
| `/{env}/riai/timescaledb/database_name` | String | Default database name |
| `/{env}/riai/timescaledb/username` | SecureString | Admin username |
| `/{env}/riai/timescaledb/password` | SecureString | Admin password |
| `/{env}/riai/timescaledb/connection_string` | SecureString | Full connection string |

## Environment Sizing

| Environment | CPU Req/Limit | Memory Req/Limit | Storage | Max Connections |
|-------------|---------------|------------------|---------|-----------------|
| sandbox | 250m/1 | 512Mi/1Gi | 5Gi | 50 |
| development | 250m/1 | 512Mi/1Gi | 5Gi | 50 |
| test | 250m/1 | 512Mi/1Gi | 10Gi | 50 |
| performance | 1/4 | 4Gi/8Gi | 50Gi | 200 |
| production | 2/4 | 4Gi/8Gi | 100Gi | 200 |

## Usage

### Pipeline

Use the `OT TimescaleDB AWS Deployment` workflow with:
- **environment**: Target environment (e.g., `devops03`)
- **stage**: `plan`, `apply`, or `destroy`

### Connecting Applications

Applications can retrieve TimescaleDB connection details from SSM:

```bash
# Get connection string
aws ssm get-parameter --name "/{env}/riai/timescaledb/connection_string" --with-decryption --query 'Parameter.Value' --output text
```

## File Structure

```
aws/timescaledb/
├── main.tf                          # Providers configuration
├── variables.tf                     # Variable definitions
├── locals.tf                        # Local values
├── versions.tf                      # Required versions
├── rai_specific.tf                  # S3 backend configuration
├── ssm-inputs.tf                    # SSM parameter reads
├── ssm-outputs.tf                   # SSM parameter writes
├── timescaledb-core.tf              # Kubernetes resources
├── outputs.tf                       # Module outputs
├── terraform.tfvars.example         # Example variables
├── timescaledb-config/
│   ├── timescaledb-configmap.yaml   # PostgreSQL tuning
│   ├── timescaledb-secret.yaml      # Database credentials
│   ├── timescaledb-service.yaml     # ClusterIP service
│   └── timescaledb-statefulset.yaml # StatefulSet with PVC
└── tfvars/
    ├── base.tfvars                  # Shared defaults
    ├── sandbox.tfvars               # Sandbox sizing
    ├── development.tfvars           # Development sizing
    ├── test.tfvars                  # Test sizing
    ├── performance.tfvars           # Performance sizing
    └── production.tfvars            # Production sizing
```
