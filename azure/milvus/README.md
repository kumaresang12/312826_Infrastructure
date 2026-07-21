# Milvus Module (Azure)

Deploys **Milvus** (distributed vector database) onto the existing AKS cluster, backed by **Azure Blob Storage** for object storage, with the bundled **etcd** (metadata) and **Pulsar** (streaming). This is the Azure port of `aws/milvus`.

The Milvus workload config (coordinators, nodes, etcd, Pulsar sizing) is cloud-agnostic and preserved from AWS; only the platform plumbing (cluster access, object storage, block storage, dedicated compute, handover) was adapted.

## Scope

- Runs on the AKS cluster provisioned by `azure/foundation`. No database or Keycloak dependency (Milvus has no auth by default).
- Creates a Storage Account + blob container for object storage, an Azure Managed Disk StorageClass for etcd/Pulsar PVCs, and (optionally) a dedicated AKS node pool.
- Milvus is exposed as an internal **ClusterIP** service (gRPC `19530`) consumed in-cluster by applications — no ingress is created.

## What it creates

- **Azure**: a `StorageV2` Storage Account + private blob container (Milvus object storage); optionally a dedicated **AKS node pool** (`nodeclass = milvus`); Key Vault handover secrets.
- **Kubernetes**: the `milvus` namespace; an Azure Managed Disk **StorageClass** (`disk.csi.azure.com`); the Milvus **Helm release** (proxy, coordinators/mixcoord, query/data/index/streaming nodes, etcd, Pulsar) with `minio.enabled=false` and `externalS3` pointed at Azure Blob.

## AWS ↔ Azure mapping

| AWS | Azure |
| --- | --- |
| EKS (Helm/kubectl over EKS API) | AKS data plane via `kube_admin_config` (kubelogin optional) |
| S3 bucket + IRSA IAM role/policy | **Storage Account + blob container**; Milvus `externalS3.cloudProvider = azure` with account name/key |
| `externalS3.host = s3.<region>.amazonaws.com` | `externalS3.host = core.windows.net` (Milvus builds `<account>.blob.core.windows.net`) |
| gp3 EBS StorageClass (`ebs.csi.aws.com`) | Managed Disk StorageClass (`disk.csi.azure.com`, `StandardSSD_LRS`) |
| Dedicated EKS node group (`nodeclass=milvus`) | Optional dedicated **AKS node pool** (`nodeclass=milvus`) |
| SSM Parameter Store handover (`/${env}/riai/milvus/*`) | Key Vault secrets (`${env}-${client_id}-milvus-*`) |
| `aws_region` | `location` |

## Design decisions

1. **Object storage** — Milvus's `azure` cloud provider talks to Blob Storage using the **storage account name as `accessKey` and the account key as `secretKey`** (`useIAM=false`), with `host = core.windows.net`. The bundled MinIO is disabled.
2. **AKS data-plane auth** — admin (client-cert) kubeconfig by default (`aks_use_admin_config = true`); set `false` for `kubelogin` once local accounts are disabled. Same as keycloak/temporal.
3. **Block storage** — a dedicated Managed Disk StorageClass with `WaitForFirstConsumer` binding backs etcd/Pulsar PVCs. Set `create_storage_class = false` to reuse the AKS built-in `managed-csi`.
4. **Dedicated compute** — the AWS module always created a dedicated node group; on Azure this is an **optional** node pool (`enable_dedicated_node_pool`, default `false`). Sandbox runs on the shared/default pool; production enables the dedicated pool for isolation. The Helm `nodeSelector`s are only set when the pool exists.
5. **No ingress** — Milvus is an internal gRPC service; downstream apps read the in-cluster endpoint from the Key Vault handover.
6. **Storage account name** — auto-generated globally-unique (`milvus<env><rand>`, ≤ 24 lowercase alphanumeric) unless `storage_account_name` is set.

## Handover

Reads (from `azure/foundation`):

- `${env}-${client_id}-aks-cluster-name`, `...-aks-resource-group`

Publishes (consumed by application deployments):

- `${env}-${client_id}-milvus-namespace` / `-host` / `-port` / `-endpoint`
- `${env}-${client_id}-milvus-storage-account-name` / `-storage-container-name`
- `${env}-${client_id}-milvus-external-url` (when a domain is resolved)

## Quick Start

### Prerequisites

- `azure/foundation` applied for the target environment (AKS handover secrets present).
- OpenTofu ≥ 1.0, and `kubelogin` only if `aks_use_admin_config = false`.

### Run

```bash
cd azure/milvus
cp terraform.tfvars.example terraform.tfvars   # edit values
tofu init \
  -backend-config="resource_group_name=<state-rg>" \
  -backend-config="storage_account_name=<state-sa>" \
  -backend-config="container_name=<state-container>" \
  -backend-config="key=milvus_<environment>.tfstate"
tofu plan  -var-file=tfvars/base.tfvars -var-file=tfvars/sandbox.tfvars
tofu apply -var-file=tfvars/base.tfvars -var-file=tfvars/sandbox.tfvars
```

### After apply

```bash
kubectl -n milvus get pods,svc,pvc
# Milvus gRPC endpoint: milvus.milvus.svc.cluster.local:19530
```

## Inputs (highlights)

`environment_name`, `client_id`, `location`, `key_vault_name`, `key_vault_resource_group_name`, `aks_use_admin_config`, `create_storage_account`, `storage_account_name`, `storage_container_name`, `create_storage_class`, `enable_dedicated_node_pool`, plus the full Milvus/etcd/Pulsar sizing set. See `variables.tf`.

## Outputs (highlights)

`namespace`, `milvus_service_endpoint`, `storage_account_name`, `storage_container_name`, `storage_class_name`, `dedicated_node_pool_enabled`, `handover_secret_prefix`. See `outputs.tf`.
