# Foundation Module (Azure)

Azure equivalent of [aws/foundation](../../aws/foundation/). **Step 5** of the migration.

Provisions the cluster-level platform: **AKS** + **Application Gateway (AGIC)** + **Azure Files** + **Workload Identity**, plus the native AKS managed add-ons. Like [azure/network](../network/README.md), it is a **standalone OpenTofu root module** with its own state, run **once per environment**.

## Scope (confirmed)

- **Core infra + native AKS add-ons (toggles)** — AGIC, Container Insights, Key Vault Secrets Provider CSI, Azure Policy, Workload Identity/OIDC.
- **Ingress** — **App Gateway + AGIC add-on** (BYO Application Gateway), the Azure-idiomatic replacement for ALB + AWS Load Balancer Controller.
- **Network plugin** — **Azure CNI** with **dynamic pod allocation** using the dedicated PODS subnet from [azure/network](../network/README.md).
- **Azure Files** — explicit **Storage Account + File Share** (the EFS equivalent); the Azure File CSI driver is built into AKS.
- **Structure** — root module + submodules mirroring AWS: [`modules/aks`](modules/aks/), [`modules/app_gateway`](modules/app_gateway/), [`modules/file_share`](modules/file_share/).

> The AWS Helm add-ons (cert-manager, cluster-autoscaler, metrics-server, nginx-ingress, Dynatrace, Prisma) are intentionally **out of scope** here — they belong to the app/Helm layer. No `helm`/`kubernetes` providers are used; every add-on is a native AKS managed add-on.

## What it creates

| Resource | Parallels (AWS) |
|---|---|
| Resource Group | — |
| **AKS cluster** (`modules/aks`) | EKS cluster |
| Default node pool (autoscaling, zones) | EKS managed node group + ASG |
| OIDC issuer + Workload Identity | EKS OIDC provider + IRSA |
| `oms_agent` → Log Analytics | CloudWatch Observability add-on |
| `key_vault_secrets_provider` CSI | (Secrets Store CSI) |
| `azure_policy_enabled` | — |
| `ingress_application_gateway` (AGIC) | AWS Load Balancer Controller |
| **Application Gateway** + public IP (`modules/app_gateway`) | ALB + EIP |
| WAF policy (optional) | ALB WAF (optional) |
| **Storage Account + File Share** (`modules/file_share`) | EFS file system + mount targets |
| Log Analytics workspace (optional) | CloudWatch log group |
| Role assignments (AGIC, cluster identity, kubelet) | IAM roles/policies |
| Sample UAMI + federated credential (optional) | sample IRSA role |

## AWS ↔ Azure mapping

| AWS | Azure |
|---|---|
| EKS cluster | `azurerm_kubernetes_cluster` |
| EKS node group + ASG | `default_node_pool` (VMSS, autoscaling) |
| Cluster IAM role | SystemAssigned managed identity |
| Node IAM role | `kubelet_identity` |
| OIDC provider | `oidc_issuer_enabled` + `workload_identity_enabled` |
| IRSA (SA → IAM role) | Federated UAMI → K8s ServiceAccount |
| `AmazonEC2ContainerRegistryReadOnly` | kubelet identity **AcrPull** |
| EKS public_access_cidrs | `api_server_access_profile.authorized_ip_ranges` |
| VPC CNI | Azure CNI (dynamic pods via PODS subnet) |
| EBS CSI | Azure Disk CSI (built-in) |
| EFS + EFS CSI | Storage Account + File Share + Azure File CSI (built-in) |
| ALB | Application Gateway |
| ALB SG | (App Gateway uses subnet NSG from azure/network) |
| AWS LB Controller | AGIC add-on |
| ALB WAF | App Gateway WAF policy |
| S3 ALB logs | (App Gateway diagnostics → Log Analytics, when wired) |
| CloudWatch Observability | Container Insights (`oms_agent` + Log Analytics) |
| SSM `ssm-inputs/outputs.tf` | `kv-inputs.tf` / `kv-outputs.tf` |

## Egress

AKS `outbound_type = userAssignedNATGateway` routes egress through the **NAT Gateway** created in [azure/network](../network/README.md) (associated with the AKS + PODS subnets), instead of an AKS-managed load balancer.

## Workload Identity (IRSA replacement)

`oidc_issuer_enabled` + `workload_identity_enabled` expose an OIDC issuer URL (published to Key Vault as `…-foundation-aks-oidc-issuer-url`). Downstream services federate a **User-Assigned Managed Identity** to a Kubernetes ServiceAccount:

```hcl
resource "azurerm_federated_identity_credential" "x" {
  parent_id = azurerm_user_assigned_identity.x.id
  audience  = ["api://AzureADTokenExchange"]
  issuer    = "<aks oidc_issuer_url>"
  subject   = "system:serviceaccount:<namespace>:<service-account>"
}
```

Set `create_sample_workload_identity = true` for a worked example.

## Handover

- **Inputs** ([kv-inputs.tf](kv-inputs.tf)): reads `…-network-vnet-id`, `…-network-aks-subnet-id`, `…-network-pods-subnet-id`, `…-network-gateway-subnet-id` from the shared Key Vault (or use the `*_override` variables with `read_network_from_key_vault = false`).
- **Outputs** ([kv-outputs.tf](kv-outputs.tf)): publishes AKS/App Gateway/Azure Files coordinates under `${environment_name}-${client_id}-<category>-<key>` (`aks`, `app-gateway`, `files`, `environment`) for downstream modules (keycloak, milvus, temporal, …).

## Quick Start

### Prerequisites
1. Steps 1–4 done: [iam-bootstrap](../iam-bootstrap/README.md), [remote-state-backend](../remote-state-backend/README.md), [parameter-store](../parameter-store/README.md) (Key Vault), and [network](../network/README.md) (VNet + subnets + NAT GW, handover published).
2. `az login` (or OIDC) with rights on the subscription; OpenTofu installed.

### Run
```bash
cp terraform.tfvars.example terraform.tfvars
# edit terraform.tfvars

tofu init \
  -backend-config="resource_group_name=<OT_BACKEND_RG_*>" \
  -backend-config="storage_account_name=<OT_BACKEND_STORAGE_ACCOUNT_*>" \
  -backend-config="container_name=tfstate" \
  -backend-config="key=foundation_devops18.tfstate" \
  -backend-config="use_azuread_auth=true"

tofu plan -out tfplan
tofu apply tfplan
```

State key uses the platform pattern `foundation_<environment>.tfstate`.

### After apply
```bash
az aks get-credentials -g <env>-riai-foundation-rg -n <env>-riai-aks
# AGIC ingress:
#   kind: Ingress  →  spec.ingressClassName: azure-application-gateway
```

## Inputs (highlights)

| Variable | Default | Description |
|---|---|---|
| `location` / `environment_name` / `client_id` | — / — / `riai` | Names + handover prefix |
| `key_vault_name` / `key_vault_resource_group_name` | — | Handover Key Vault |
| `kubernetes_version` | `""` | Empty = region default |
| `private_cluster_enabled` | `false` | Private API server (prod) |
| `api_server_authorized_ip_ranges` | `[]` | Public API allow-list |
| `node_pool_vm_size` | `Standard_D8s_v5` | Default node pool SKU |
| `node_pool_min/max_count` | `2` / `4` | Autoscaler bounds |
| `network_policy` | `calico` | azure / calico / cilium |
| `enable_application_gateway` | `true` | App Gateway + AGIC |
| `app_gateway_sku` / `app_gateway_enable_waf` | `Standard_v2` / `false` | WAF needs `WAF_v2` |
| `enable_file_share` / `file_share_protocol` | `true` / `SMB` | Azure Files (NFS = Premium) |
| `enable_container_insights` | `true` | Container Insights + Log Analytics |
| `enable_workload_identity` | `true` | OIDC + Workload Identity |
| `enable_acr_pull` / `acr_id` | `false` / `""` | kubelet AcrPull |
| `create_sample_workload_identity` | `false` | Demo UAMI + federated credential |
| `publish_handover_outputs` | `true` | Write outputs to Key Vault |

See [variables.tf](variables.tf) for the full list.

## Outputs (highlights)

| Output | Description |
|---|---|
| `aks_cluster_name` / `aks_cluster_id` | AKS cluster |
| `aks_oidc_issuer_url` | Workload Identity issuer |
| `aks_kubelet_identity_object_id` | Node identity |
| `app_gateway_id` / `app_gateway_public_ip` | Ingress |
| `file_share_storage_account_name` / `file_share_name` | Azure Files |
| `log_analytics_workspace_id` | Container Insights |

## Pending (not in this step)
- Azure deployment **workflow** (ported in step 7), including the `aks-ip-whitelist` runner-IP step replacing `eks-ip-whitelist`.
- Helm/app-layer add-ons (cert-manager, cluster-autoscaler, metrics-server, nginx, Dynatrace, Prisma).
- App Gateway **diagnostic settings** → Log Analytics (the S3 ALB-logs equivalent) and optional Key Vault TLS cert wiring for HTTPS listeners.
