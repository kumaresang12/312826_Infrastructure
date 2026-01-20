# Milvus on AWS EKS

This module deploys [Milvus](https://milvus.io/) vector database on an existing AWS EKS cluster using Helm.

## Overview

Milvus is an open-source vector database built for scalable similarity search. This deployment follows the [official Milvus EKS deployment guide](https://milvus.io/docs/eks.md) and includes:

- **S3 Integration**: Uses AWS S3 for object storage instead of MinIO (recommended for production)
- **IAM Roles for Service Accounts (IRSA)**: Secure access to S3 without static credentials
- **GP3 Storage Class**: High-performance EBS storage for etcd metadata
- **HA Configuration**: Multi-replica deployment with active standby for coordinators
- **Pulsar**: Message streaming for distributed deployment

## Prerequisites

- An existing EKS cluster (deployed via the `eks` module)
- AWS EBS CSI Driver installed on the cluster
- OIDC provider configured for the EKS cluster (required for IRSA)
- Helm 3.x
- kubectl configured to access the cluster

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

### Quick Start

1. Navigate to the milvus directory:
   ```bash
   cd aws/milvus
   ```

2. Initialize Terraform:
   ```bash
   terraform init -backend-config="key=milvus/dev/terraform.tfstate"
   ```

3. Plan the deployment:
   ```bash
   terraform plan -var-file="environments/terraform.tfvars"
   ```

4. Apply the configuration:
   ```bash
   terraform apply -var-file="environments/terraform.tfvars"
   ```

### Using Different Environments

For devops03 environment:
```bash
terraform init -backend-config="key=milvus/devops03/terraform.tfstate"
terraform apply -var-file="environments/devops03.tfvars"
```

## Configuration

### Required Variables

| Variable | Description | Example |
|----------|-------------|---------|
| `aws_region` | AWS region | `us-east-1` |
| `environment` | Environment name | `dev` |
| `eks_cluster_name` | EKS cluster name | `eks-devops03-sb-01` |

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
