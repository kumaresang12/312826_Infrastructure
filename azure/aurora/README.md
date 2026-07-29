# Aurora Module (Azure)

Azure equivalent of [aws/aurora](../../aws/aurora/). **Step 6** of the migration.

Provisions **Azure Database for PostgreSQL Flexible Server** — the replacement for the AWS Aurora PostgreSQL cluster. Like [azure/network](../network/README.md) and [azure/foundation](../foundation/README.md), it is a **standalone OpenTofu root module** with its own state, run **once per environment**.

> The folder keeps the AWS name (`aurora`) for structure parity; the Azure resources use the `-pg` suffix and the handover category `postgres`.

## Aurora → Flexible Server model

Aurora is a clustered, multi-instance service (writer + reader endpoints, shared storage). PostgreSQL Flexible Server is a single instance with optional **zone-redundant HA standby** and optional **read replicas**:

| Aurora | Flexible Server |
|---|---|
| `aws_rds_cluster` + `aws_rds_cluster_instance` (writer) | `azurerm_postgresql_flexible_server` |
| cluster writer endpoint | server `fqdn` |
| cluster reader endpoint | read replica FQDNs (optional) |
| multi-AZ cluster failover | `high_availability { mode = ZoneRedundant }` (optional) |
| `aws_db_subnet_group` (private subnets) | `delegated_subnet_id` (the DB subnet from azure/network) |
| `aws_security_group` (5432 from VPC/VPN) | NSG on the DB subnet + private access (no public endpoint) |
| `aws_rds_cluster_parameter_group` `rds.force_ssl = 1` | `azurerm_postgresql_flexible_server_configuration` `require_secure_transport = on` |
| enhanced monitoring IAM role + CloudWatch logs export | `azurerm_monitor_diagnostic_setting` → Log Analytics (optional) |
| `storage_encrypted = true` | encrypted at rest by default |
| master username/password in SSM SecureString | admin login/password in handover Key Vault |

## Design decisions (confirmed)

- **Authentication**: **password auth** (parity with Aurora's master user/password). Admin password is supplied via `TF_VAR_administrator_password` and published to the handover Key Vault.
- **Connectivity**: **private access** — VNet injection into the delegated DB subnet + a **private DNS zone** (`<name>.private.postgres.database.azure.com`). No public endpoint. Mirrors Aurora's private subnet group.
- **Private DNS zone**: **created by this module** (+ VNet link). Use `create_private_dns_zone = false` + `existing_private_dns_zone_id` to bring your own.
- **HA / replicas**: single instance by default, with optional **zone-redundant HA standby** (`enable_high_availability`) and optional **read replicas** (`read_replica_count`) — both off by default (sandbox parity).
- **Databases**: creates the default `postgres` database only (parity); an optional `databases` list pre-creates extras (e.g. `keycloak`, `temporal`).

## Connectivity prerequisites

Private access requires the DB subnet to be **delegated** to `Microsoft.DBforPostgreSQL/flexibleServers` — already configured by [azure/network](../network/README.md) (the `db` subnet). The private DNS zone is linked to the VNet so in-VNet clients (and peered/hub networks) resolve the server FQDN to its private IP.

## SKU mapping

| AWS instance class | Azure SKU (suggested) |
|---|---|
| `db.t4g.medium` (sandbox/dev/test) | `B_Standard_B2s` (Burstable) |
| `db.r6g.2xlarge` (performance/prod) | `MO_Standard_E8ds_v5` (Memory Optimized) |

> HA (`enable_high_availability`) and read replicas require a **General Purpose** or **Memory Optimized** SKU — they are not available on Burstable (`B_*`).

## Handover

- **Inputs** ([kv-inputs.tf](kv-inputs.tf)): reads `…-network-vnet-id` (for the DNS zone link) and `…-network-db-subnet-id` (delegated subnet) from the shared Key Vault. Use the `*_override` variables with `read_network_from_key_vault = false`.
- **Outputs** ([kv-outputs.tf](kv-outputs.tf)): publishes connection coordinates under `${environment_name}-${client_id}-postgres-<key>` (`host`, `port`, `database-name`, `administrator-login`, `version`, `replica-hosts`, …) plus the admin password as `${environment_name}-${client_id}-postgres-administrator-password`, for downstream modules (keycloak, temporal, milvus, …).

## Quick Start

### Prerequisites
1. Steps 1–4 done, in particular [parameter-store](../parameter-store/README.md) (Key Vault) and [network](../network/README.md) (VNet + delegated DB subnet, handover published). The [foundation](../foundation/README.md) (step 5) Log Analytics workspace is optional, for diagnostics.
2. `az login` (or OIDC) with rights on the subscription; OpenTofu installed.

### Run
```bash
cp terraform.tfvars.example terraform.tfvars
# edit terraform.tfvars
export TF_VAR_administrator_password='<strong-password>'   # PowerShell: $env:TF_VAR_administrator_password='...'

tofu init \
  -backend-config="resource_group_name=<OT_BACKEND_RG_*>" \
  -backend-config="storage_account_name=<OT_BACKEND_STORAGE_ACCOUNT_*>" \
  -backend-config="container_name=tfstate" \
  -backend-config="key=aurora_devops18.tfstate" \
  -backend-config="use_azuread_auth=true"

tofu plan -out tfplan
tofu apply tfplan
```

State key uses the platform pattern `aurora_<environment>.tfstate`.

### Connect (from within the VNet)
```bash
psql "host=<env>-riai-pg.private.postgres.database.azure.com port=5432 dbname=postgres user=admincoe sslmode=require"
```

## Inputs (highlights)

| Variable | Default | Description |
|---|---|---|
| `location` / `environment_name` / `client_id` | — / — / `riai` | Names + handover prefix |
| `key_vault_name` / `key_vault_resource_group_name` | — | Handover Key Vault |
| `postgresql_version` | `16` | PostgreSQL major version |
| `sku_name` | `B_Standard_B2s` | Compute SKU (B_/GP_/MO_) |
| `storage_mb` | `32768` | Storage size (auto-grow on) |
| `administrator_login` | `admincoe` | Admin user |
| `administrator_password` | — | Admin password (`TF_VAR_…`) |
| `database_name` / `databases` | `postgres` / `[]` | Default + optional extra DBs |
| `backup_retention_days` | `7` | Backup retention |
| `enable_high_availability` | `false` | Zone-redundant HA standby |
| `read_replica_count` | `0` | Read replicas (reader endpoint) |
| `require_secure_transport` | `true` | Enforce TLS (force_ssl) |
| `create_private_dns_zone` | `true` | Create DNS zone + VNet link |
| `enable_diagnostics` / `log_analytics_workspace_id` | `false` / `""` | Diagnostics → Log Analytics |
| `publish_handover_outputs` | `true` | Write outputs to Key Vault |

See [variables.tf](variables.tf) for the full list.

## Outputs (highlights)

| Output | Description |
|---|---|
| `fqdn` | Server FQDN (writer endpoint) |
| `server_id` / `server_name` | Flexible Server |
| `port` / `database_name` | Connection coordinates |
| `replica_fqdns` | Read replica FQDNs |
| `private_dns_zone_id` | Private DNS zone |

## Pending (not in this step)
- Azure deployment **workflow** (ported in step 7), supplying `TF_VAR_administrator_password` from the CI secret (parallels `AURORA_MASTER_PASSWORD`).
- Per-app database/role provisioning (created out-of-band by downstream modules, as in AWS) — or via the optional `databases` list + a future `postgresql` provider step.
- Optional **Entra ID administrator** / passwordless auth (the azure-postgres skill) — deferred; password auth chosen for parity.
