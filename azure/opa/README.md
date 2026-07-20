# OPA Module (Azure)

Deploys **OPA** (Open Policy Agent) onto the existing AKS cluster with a **bundle-sync sidecar** that pulls the policy bundle from **Azure Blob Storage**. This is the Azure port of `aws/opa`.

The OPA server + sidecar pattern is preserved from AWS; only the platform plumbing (cluster access, bundle storage + auth, handover) was adapted. OPA is exposed as an internal **ClusterIP** service (HTTP `8181`) consumed in-cluster by applications.

## Scope

- Runs on the AKS cluster provisioned by `azure/foundation`. No database or Keycloak dependency.
- Creates a Storage Account + blob container for the policy bundle, uploads `opa-config/bundle.tar.gz`, and deploys OPA + a sidecar that syncs the bundle.

## What it creates

- **Azure**: a `StorageV2` Storage Account + private blob container; the policy bundle uploaded as a blob (`bundles/bundle.tar.gz`); Key Vault handover secrets (incl. the bearer token).
- **Kubernetes** (namespace `opa`): a plain service account; `opa-credentials` secret (bearer token) and `opa-storage` secret (storage account name + key); the `opa-runtime-config` ConfigMap; the OPA **Deployment** (OPA server + Azure-CLI bundle-sync sidecar); the OPA **Service** (ClusterIP).

## AWS ↔ Azure mapping

| AWS | Azure |
| --- | --- |
| EKS (kubectl over EKS API) | AKS data plane via `kube_admin_config` (kubelogin optional) |
| S3 bucket + IRSA IAM role/policy | **Storage Account + blob container**; sidecar uses the account key from a Kubernetes secret |
| Sidecar `amazonlinux` + `aws s3 cp` | Sidecar `mcr.microsoft.com/azure-cli` + `az storage blob download` |
| Bearer token → SSM SecureString (KMS CMK) | Bearer token → Key Vault secret (KV-managed encryption) + Kubernetes secret |
| SSM Parameter Store handover (`/${env}/riai/opa/*`) | Key Vault secrets (`${env}-${client_id}-opa-*`) |
| `aws_region` | `location` |

## Design decisions

1. **Bundle storage** — the sidecar authenticates to Blob with the **storage account key** (from the `opa-storage` secret) and `az storage blob download`, then serves the bundle over a local HTTP server that OPA polls. This replaces IRSA-based S3 access; no workload identity is required.
2. **AKS data-plane auth** — admin (client-cert) kubeconfig by default (`aks_use_admin_config = true`); set `false` for `kubelogin`.
3. **Bearer token** — generated (or supplied) and stored in the Key Vault (rotation-safe `ignore_changes`) and a Kubernetes secret. Token auth is wired but left disabled on the OPA server by default (parity with AWS).
4. **No ingress** — OPA is an internal HTTP service; downstream apps read the in-cluster endpoint from the Key Vault handover.
5. **Storage account name** — auto-generated globally-unique (`opa<env><rand>`, ≤ 24 lowercase alphanumeric) unless `storage_account_name` is set. Data-plane ops use the account key (`storage_use_azuread = false`) since the CI SP holds Contributor, not a Blob data role.

## Handover

Reads (from `azure/foundation`): `${env}-${client_id}-aks-cluster-name`, `...-aks-resource-group`.

Publishes: `${env}-${client_id}-opa-namespace` / `-host` / `-port` / `-endpoint`, `...-opa-storage-account-name` / `-storage-container-name`, `...-opa-bundle-name`, `...-opa-bearer-token`, and `...-opa-external-url` (when a domain is resolved).

## Quick Start

```bash
cd azure/opa
cp terraform.tfvars.example terraform.tfvars   # edit values
tofu init \
  -backend-config="resource_group_name=<state-rg>" \
  -backend-config="storage_account_name=<state-sa>" \
  -backend-config="container_name=<state-container>" \
  -backend-config="key=opa_<environment>.tfstate"
tofu plan  -var-file=tfvars/base.tfvars -var-file=tfvars/sandbox.tfvars
tofu apply -var-file=tfvars/base.tfvars -var-file=tfvars/sandbox.tfvars
```

### After apply

```bash
kubectl -n opa get pods,svc
# OPA endpoint: http://opa.opa.svc.cluster.local:8181  (e.g. GET /health)
```

## Updating the policy bundle

Replace `opa-config/bundle.tar.gz` and re-apply — Terraform re-uploads the blob (its `content_md5` changes), and the sidecar pulls the new version within `opa_sync_interval_seconds`.

## Inputs / Outputs (highlights)

Inputs: `environment_name`, `client_id`, `location`, `key_vault_name`, `key_vault_resource_group_name`, `aks_use_admin_config`, `create_storage_account`, `storage_container_name`, `opa_sync_interval_seconds`, `opa_bundle_name`, `opa_bearer_token` (sensitive). See `variables.tf`.

Outputs: `opa_namespace`, `opa_service_endpoint`, `storage_account_name`, `storage_container_name`, `bundle_blob_name`, `handover_secret_prefix`. See `outputs.tf`.
