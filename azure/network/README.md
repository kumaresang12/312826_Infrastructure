# Network Module (Azure)

Azure equivalent of [aws/network](../../aws/network/). **Step 4** of the migration.

> **Important structural difference:** the AWS network module is **CloudFormation** ([riai-vpc.yaml](../../aws/network/infra/cloudformation/riai-vpc.yaml)) deployed imperatively by [cli_network_aws_deployment.yml](../../.github/workflows/cli_network_aws_deployment.yml) (which also derives the subnet CIDRs and creates the Transit Gateway + Hub peering). The Azure version is a **standalone OpenTofu root module** — it has its own state and is meant to be run **once per environment**, separately from the orchestrated component deployment.

## What it creates

| Resource | Parallels (AWS) |
|---|---|
| Resource Group | — (AWS has no RG concept) |
| **Virtual Network** | VPC |
| Subnet **AKS** | private EKS subnets |
| Subnet **PODS** | (new) Azure CNI dynamic pod allocation |
| Subnet **GATEWAY** | public subnets (`kubernetes.io/role/elb`) → App Gateway subnet |
| Subnet **DB** (delegated to PostgreSQL Flexible Server) | private SQL subnets |
| **NAT Gateway** + public IP (on AKS + PODS) | per-AZ NAT Gateways + EIPs |
| **NSGs** per subnet | `ControlPlaneSecurityGroup` |
| **VNet flow logs** (optional) | VPC Flow Logs → CloudWatch |
| **Hub-Spoke VNet peering** (optional) | Transit Gateway attachment + Hub peering |
| Key Vault handover secrets | SSM `ssm-outputs.tf` |

Azure provides implicit internet egress and system routes, so there is **no Internet Gateway / per-AZ route table** plumbing — the NAT Gateway is subnet-associated and replaces the AWS IGW + NAT + route-table set.

## Subnet layout (Azure-idiomatic)

The AWS 6-subnet layout (2 public `/22`, 2 EKS `/18`, 2 SQL `/22`) is simplified to **4 role-based subnets**. For a `/16` VNet the defaults are derived (override any of them explicitly):

| Subnet | Default CIDR (for `x.y.0.0/16`) | Derivation | Purpose |
|---|---|---|---|
| AKS | `x.y.0.0/18` | `cidrsubnet(vnet, 2, 0)` | AKS node pool |
| PODS | `x.y.64.0/18` | `cidrsubnet(vnet, 2, 1)` | Azure CNI pod IPs |
| GATEWAY | `x.y.128.0/24` | `cidrsubnet(vnet, 8, 128)` | Application Gateway / ingress |
| DB | `x.y.129.0/24` | `cidrsubnet(vnet, 8, 129)` | PostgreSQL Flexible Server (delegated) |

> The AWS workflow required a `/16` and computed subnet blocks from `VPC_BLOCK`. This module keeps the `/16` convention and moves that math into Terraform `cidrsubnet()` locals.

## AWS ↔ Azure mapping

| AWS | Azure |
|---|---|
| `VPC_BLOCK` (env var) | `vnet_block` |
| `AWS_REGION` | `location` |
| `AWS::EC2::VPC` | `azurerm_virtual_network` |
| `AWS::EC2::Subnet` | `azurerm_subnet` |
| `AWS::EC2::InternetGateway` + `Route 0.0.0.0/0` | implicit (system route) |
| `AWS::EC2::NatGateway` + `EIP` | `azurerm_nat_gateway` + `azurerm_public_ip` |
| `AWS::EC2::RouteTable` / associations | implicit + NAT GW subnet association |
| `ControlPlaneSecurityGroup` | `azurerm_network_security_group` (per subnet) |
| `AWS::EC2::FlowLog` → CloudWatch | `azurerm_network_watcher_flow_log` (+ Traffic Analytics) |
| Transit Gateway + Hub peering (workflow) | `azurerm_virtual_network_peering` |
| SQL subnet | DB subnet delegated to `Microsoft.DBforPostgreSQL/flexibleServers` |
| SSM `ssm-outputs.tf` | Key Vault handover (`kv-outputs.tf`) |
| CloudFormation stack outputs | `outputs.tf` |

## Hub-Spoke connectivity

The AWS Transit Gateway attachment + Hub peering is replaced by **VNet peering**, gated behind `enable_hub_peering` (default `false`, pending confirmation of the hub design — open question #5 in the analysis):

- `enable_hub_peering = true` + `hub_virtual_network_id` → creates the **spoke → hub** peering.
- `create_hub_side_peering = true` (+ `hub_virtual_network_name`, `hub_resource_group_name`) → also creates the **hub → spoke** peering. Requires the hub VNet to be in the **same subscription/tenant** and the deploying identity to hold **Network Contributor** on the hub RG. If the hub is in another tenant/subscription, create the reverse peering from the hub side separately.

## Handover (Key Vault)

Network is an **upstream** module: with `publish_handover_outputs = true` it writes VNet/subnet IDs to the shared Key Vault (see [azure/parameter-store](../parameter-store/README.md)) so downstream modules read them via the `kv-inputs` pattern. Secret names follow the step-3 convention:

```
${environment_name}-${client_id}-network-<key>
e.g. devops18-riai-network-vnet-id
     devops18-riai-network-aks-subnet-id
     devops18-riai-network-db-subnet-id
```

The GitHub Actions Service Principal already has **Key Vault Secrets Officer** via iam-bootstrap (`enable_keyvault_access`), so it can write these.

## Quick Start

### Prerequisites
1. [iam-bootstrap](../iam-bootstrap/README.md) (step 1), [remote-state-backend](../remote-state-backend/README.md) (step 2) and the [Key Vault handover store](../parameter-store/README.md) (step 3) already provisioned.
2. `az login` (or OIDC) with rights on the target subscription.
3. OpenTofu installed.

### Run

```bash
cp terraform.tfvars.example terraform.tfvars
# edit terraform.tfvars

tofu init \
  -backend-config="resource_group_name=<OT_BACKEND_RG_*>" \
  -backend-config="storage_account_name=<OT_BACKEND_STORAGE_ACCOUNT_*>" \
  -backend-config="container_name=tfstate" \
  -backend-config="key=network_devops18.tfstate" \
  -backend-config="use_azuread_auth=true"

tofu plan -out tfplan
tofu apply tfplan
```

State key uses the same `${application}_${environment}.tfstate` pattern as the rest of the platform (`network_<environment>.tfstate`).

## Inputs (highlights)

| Variable | Default | Description |
|---|---|---|
| `location` | — | Azure region |
| `environment_name` | — | e.g. `devops18` |
| `client_id` | `riai` | Short identifier for names + handover prefix |
| `vnet_block` | — | VNet CIDR (recommend `/16`) |
| `aks/pods/gateway/db_subnet_prefix` | `""` | Override the derived subnet CIDRs |
| `enable_nat_gateway` | `true` | NAT Gateway for AKS/PODS egress |
| `enable_flow_logs` | `false` | VNet flow logs via Network Watcher |
| `enable_hub_peering` | `false` | Spoke→hub VNet peering |
| `create_hub_side_peering` | `false` | Also create hub→spoke peering |
| `publish_handover_outputs` | `true` | Write outputs to the handover Key Vault |
| `key_vault_name` / `key_vault_resource_group_name` | `""` | Handover Key Vault |

See [variables.tf](variables.tf) for the full list.

## Outputs (highlights)

| Output | Description |
|---|---|
| `vnet_id` | VNet resource ID (parallels `VpcId`) |
| `aks_subnet_id` / `pods_subnet_id` / `gateway_subnet_id` / `db_subnet_id` | Subnet IDs |
| `subnet_ids` / `subnet_cidrs` | Maps by role |
| `nat_gateway_id` / `nat_public_ip` | NAT Gateway + egress IP |
| `nsg_ids` | NSG IDs by role |
| `hub_peering_id` | Spoke→hub peering ID |

## Pending (not in this step)
- The Azure deployment **workflow** (`cli_network_azure_deployment.yml` / OpenTofu equivalent) — ported with the other workflows.
- Optional **private DNS zones** (e.g. `privatelink.postgres.database.azure.com`) — handled by the DB module (step 6) or a dedicated DNS step.
