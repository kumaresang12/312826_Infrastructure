# Milvus on AWS EKS

This module deploys [Milvus](https://milvus.io/) vector database on an existing AWS EKS cluster using Helm.

## Overview

Milvus is an open-source vector database built for scalable similarity search. This deployment follows the [official Milvus EKS deployment guide](https://milvus.io/docs/eks.md) and includes:

- **S3 Integration**: Uses AWS S3 for object storage instead of MinIO (recommended for production)
- **IAM Roles for Service Accounts (IRSA)**: Secure access to S3 without static credentials
- **GP3 Storage Class**: High-performance EBS storage for etcd metadata
- **HA Configuration**: Multi-replica deployment with active standby for coordinators
- **Pulsar**: Message streaming for distributed deployment
- **SSM Integration**: Reads configuration from SSM Parameter Store (populated by EKS pipeline)

## Prerequisites

- An existing EKS cluster (deployed via the `eks` module)
- SSM parameters populated by the EKS pipeline (see SSM Dependencies below)
- AWS EBS CSI Driver installed on the cluster
- OIDC provider configured for the EKS cluster (required for IRSA)
- Helm 3.x
- kubectl configured to access the cluster

## SSM Dependencies

This module reads the following SSM parameters (written by the EKS pipeline):

| SSM Path | Description |
|----------|-------------|
| `/riai/{env}/eks/cluster_name` | EKS cluster name |
| `/riai/{env}/eks/cluster_endpoint` | EKS API endpoint |
| `/riai/{env}/eks/oidc_provider_arn` | OIDC provider ARN for IRSA |
| `/riai/{env}/eks/oidc_provider_url` | OIDC provider URL |
| `/riai/{env}/vpc/id` | VPC ID |
| `/riai/{env}/alb/https_listener_arn` | ALB listener ARN (optional) |
| `/riai/{env}/autoscaling/group_name` | ASG name (optional) |

## SSM Outputs

This module writes the following SSM parameters for downstream consumers:

| SSM Path | Description |
|----------|-------------|
| `/riai/{env}/milvus/endpoint` | Milvus service endpoint |
| `/riai/{env}/milvus/host` | Milvus host |
| `/riai/{env}/milvus/port` | Milvus port |
| `/riai/{env}/milvus/namespace` | Kubernetes namespace |
| `/riai/{env}/milvus/s3_bucket` | S3 bucket name |

## Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                         EKS Cluster                              │
│  ┌──────────────────────────────────────────────────────────┐   │
│  │                    Milvus Namespace                       │   │
│  │                                                           │   │
│  │  ┌─────────┐  ┌─────────┐  ┌─────────┐  ┌─────────┐     │   │
│  │  │  Proxy  │  │  Root   │  │  Query  │  │  Index  │     │   │
│  │  │ (x2 HA) │  │  Coord  │  │  Coord  │  │  Coord  │     │   │
│  │  └────┬────┘  └────┬────┘  └────┬────┘  └────┬────┘     │   │
│  │       │            │            │            │            │   │
│  │  ┌────┴────┐  ┌────┴────┐  ┌────┴────┐  ┌────┴────┐     │   │
│  │  │  Data   │  │  Query  │  │  Index  │  │  Data   │     │   │
│  │  │  Node   │  │  Node   │  │  Node   │  │  Coord  │     │   │
│  │  └─────────┘  └─────────┘  └─────────┘  └─────────┘     │   │
│  │                                                           │   │
│  │  ┌─────────────────────┐  ┌─────────────────────┐       │   │
│  │  │       etcd          │  │       Pulsar        │       │   │
│  │  │    (gp3 EBS)        │  │   (message queue)   │       │   │
│  │  └─────────────────────┘  └─────────────────────┘       │   │
│  └──────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────┘
                              │
                              ▼
                    ┌─────────────────┐
                    │    AWS S3       │
                    │  (Vector Data)  │
                    └─────────────────┘
```

## Usage

### GitHub Actions (Recommended)

Use the GitHub Actions workflow to deploy Milvus:

1. Go to **Actions** → **Deploy Milvus**
2. Select the environment: `sandbox`, `development`, or `production`
3. Choose the action: `plan`, `apply`, or `destroy`
4. Click **Run workflow**

### tfvars Structure

Configuration is split into layered tfvars files:

```
aws/milvus/tfvars/
├── base.tfvars       # Shared settings (namespaces, service config)
├── sandbox.tfvars    # Sandbox/dev settings (minimal resources)
└── production.tfvars # Production settings (HA, full resources)
```

### Local Development

1. Navigate to the milvus directory:
   ```bash
   cd aws/milvus
   ```

2. Initialize OpenTofu:
   ```bash
   tofu init \
     -backend-config="bucket=devops-ot-statefiles-sandbox" \
     -backend-config="key=milvus_devops18.tfstate" \
     -backend-config="region=us-east-1" \
     -backend-config="encrypt=true"
   ```

3. Plan the deployment:
   ```bash
   tofu plan \
     -var="aws_region=us-east-1" \
     -var="environment_name=devops18" \
     -var="environment_type=sandbox" \
     -var-file="tfvars/base.tfvars" \
     -var-file="tfvars/sandbox.tfvars"
   ```

4. Apply the configuration:
   ```bash
   tofu apply \
     -var="aws_region=us-east-1" \
     -var="environment_name=devops18" \
     -var="environment_type=sandbox" \
     -var-file="tfvars/base.tfvars" \
     -var-file="tfvars/sandbox.tfvars"
   ```

## Configuration

### Required Variables

| Variable | Description | Example |
|----------|-------------|---------|
| `aws_region` | AWS region | `us-east-1` |
| `environment_name` | Environment name (for SSM paths) | `devops18` |
| `environment_type` | Environment type | `sandbox` |

### Optional Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `milvus_namespace` | `milvus` | Kubernetes namespace |
| `milvus_release_name` | `milvus` | Helm release name |
| `create_s3_bucket` | `true` | Create new S3 bucket |
| `s3_use_iam_role` | `true` | Use IRSA for S3 access |
| `milvus_cluster_enabled` | `true` | Enable cluster mode |
| `coordinator_active_standby` | `true` | Enable HA for coordinators |

## S3 Authentication

### Option 1: IAM Roles for Service Accounts (Recommended)

```hcl
s3_use_iam_role = true
```

This creates an IAM role with the necessary S3 permissions and associates it with the Milvus service account using IRSA.

### Option 2: Access Keys

```hcl
s3_use_iam_role = false
s3_access_key   = "your-access-key"
s3_secret_key   = "your-secret-key"
```

**Note**: Using access keys is not recommended for production. Pass secrets via environment variables:
```bash
export TF_VAR_s3_access_key="your-access-key"
export TF_VAR_s3_secret_key="your-secret-key"
```

## Connecting to Milvus

### From within the cluster

```python
from pymilvus import connections

connections.connect(
    alias="default",
    host="milvus.milvus-dev.svc.cluster.local",
    port="19530"
)
```

### Port forwarding for local development

```bash
kubectl port-forward svc/milvus -n milvus-dev 19530:19530
```

Then connect to `localhost:19530`.

## Outputs

| Output | Description |
|--------|-------------|
| `namespace` | Kubernetes namespace |
| `milvus_service_endpoint` | Internal service endpoint |
| `s3_bucket_name` | S3 bucket name for storage |
| `milvus_iam_role_arn` | IAM role ARN (if using IRSA) |
| `storage_class_name` | Created storage class name |

## Cleanup

To destroy the Milvus deployment:

```bash
terraform destroy -var-file="environments/terraform.tfvars"
```

**Warning**: If `s3_bucket_force_destroy = false` (default), you must empty the S3 bucket before destroying.

## Troubleshooting

### Pods not starting

1. Check storage class:
   ```bash
   kubectl get storageclass
   ```

2. Check PVC status:
   ```bash
   kubectl get pvc -n milvus-dev
   ```

3. Check pod events:
   ```bash
   kubectl describe pod -n milvus-dev -l app.kubernetes.io/name=milvus
   ```

### S3 access issues

1. Verify IRSA is configured:
   ```bash
   kubectl describe sa milvus -n milvus-dev
   ```

2. Check IAM role trust policy in AWS Console

3. Test S3 access from a pod:
   ```bash
   kubectl run test-s3 --rm -it --image=amazon/aws-cli -n milvus-dev -- s3 ls s3://your-bucket-name
   ```

### Testing connectivity

1. Port forward Milvus service:
   ```bash
   kubectl port-forward svc/milvus -n milvus-dev 19530:19530
   ```

2. Create a virtual environment and install `pymilvus` to connect and perform operations.

```bash
python -m venv venv
source venv/bin/activate  # On Windows use `venv\Scripts\activate`
pip install pymilvus
```

3. Connect using the provided Python script hello_milvius.py.

```bash
python hello_milvus.py
```


## References

- [Milvus Documentation](https://milvus.io/docs)
- [Milvus Helm Charts](https://github.com/zilliztech/milvus-helm)
- [Deploy Milvus on EKS](https://milvus.io/docs/eks.md)
- [Milvus Sizing Tool](https://milvus.io/tools/sizing)

## milvus-backup Tool

The optional `milvus-backup` tool is deployed by the same pipeline as Milvus,
gated by `enable_milvus_backup` (default `false`). Enabling it provisions:

| Resource | Name | Notes |
|---|---|---|
| Namespace | `milvus-backup` | Isolated from the Milvus runtime namespace |
| ServiceAccount | `milvus-backup` | Annotated for IRSA |
| IAM Role | `milvus-backup-role-${env}` | Least-privilege: Read source Milvus bucket + RW on backup prefix |
| IAM Policy | `MilvusBackupS3-${env}` | Prefix-scoped to `milvus/` inside the backup bucket |
| S3 Bucket | `${env}-${client_id}-database-backup-s3` | Per-env; shared across DBs via prefixes (`milvus/`, `memgraph/`, ...) |
| Deployment | `milvus-backup` | Image `milvusdb/milvus-backup:v0.5.15`; server mode on port 8080 |
| Service | `milvus-backup` | ClusterIP on port 8080 |
| ConfigMap | `milvus-backup-config` | Rendered `backup.yaml` |
| CronJob | `milvus-backup-scheduler` | Nightly at 02:00 UTC (configurable) |

### Pre-requisites addressed automatically

- Dedicated namespace (`milvus-backup`) and dedicated ServiceAccount with IRSA.
- Pod spec sets `enableServiceLinks: false` — required to prevent the tool from
  crashing on the `MILVUS_PORT=tcp://IP:19530` env var Kubernetes injects into
  every pod that shares a namespace with the `milvus` Service.
- ConfigMap generated from Terraform (`backup.yaml`) with the correct
  cross-namespace Milvus service DNS and both source/destination bucket names.
- Retention is enforced by S3 lifecycle (no CronJob cleanup needed).

### Enable per environment

In the env-specific tfvars (e.g. `tfvars/sandbox.tfvars`):

```hcl
enable_milvus_backup         = true
milvus_backup_retention_days = 7          # sandbox
# milvus_backup_cron_schedule  = "0 2 * * *"  # nightly at 02:00 UTC (default)
```

### Idempotency (skip-if-already-installed)

Terraform provides idempotency via state ownership. First apply creates
resources; subsequent applies detect no drift and are no-ops. If a previous
manual install of `milvus-backup` exists in the cluster (i.e. resources exist
but are not in Terraform state), import them once before the first apply:

```bash
terraform import 'kubernetes_namespace.milvus_backup[0]'     milvus-backup
terraform import 'kubernetes_service_account.milvus_backup[0]'  milvus-backup/milvus-backup
terraform import 'kubernetes_config_map.milvus_backup[0]'    milvus-backup/milvus-backup-config
terraform import 'kubernetes_deployment.milvus_backup[0]'    milvus-backup/milvus-backup
terraform import 'kubernetes_service.milvus_backup[0]'       milvus-backup/milvus-backup
terraform import 'kubernetes_cron_job_v1.milvus_backup[0]'   milvus-backup/milvus-backup-scheduler
```

### Trigger an ad-hoc backup

```bash
BACKUP_NAME="manual-$(date -u +%Y%m%dT%H%M%SZ)"
kubectl exec -n milvus-backup deploy/milvus-backup -- \
  curl -s -X POST http://localhost:8080/api/v1/create \
       -H "Content-Type: application/json" \
       -d "{\"async\":true,\"backup_name\":\"$BACKUP_NAME\"}"
```

### List backups

```bash
kubectl exec -n milvus-backup deploy/milvus-backup -- \
  curl -s http://localhost:8080/api/v1/list
```

### SSM outputs (for consumers)

| SSM parameter | Description |
|---|---|
| `/${env}/riai/milvus-backup/namespace` | Kubernetes namespace |
| `/${env}/riai/milvus-backup/endpoint` | Internal REST API URL |
| `/${env}/riai/milvus-backup/image` | Deployed image tag |
| `/${env}/riai/milvus-backup/s3_bucket` | Backup bucket name |
| `/${env}/riai/milvus-backup/s3_root_path` | Prefix inside the bucket (e.g. `milvus`) |
| `/${env}/riai/milvus-backup/iam_role_arn` | IRSA role ARN |

