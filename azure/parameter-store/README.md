# Parameter Store → Azure Key Vault (handover store)

**Step 3** of the migration: the replacement for the AWS **SSM Parameter Store** used as the loose-coupling handover store between pipelines.

In AWS, components never read each other's Terraform state. Instead, an upstream module writes outputs to SSM Parameter Store (`ssm-outputs.tf`) under `/${environment_name}/riai/...` and a downstream module reads them back (`ssm-inputs.tf`, via `data "aws_ssm_parameter"`). A `validate-environment` step pre-checks the required keys exist before plan/apply.

## Decision: Azure Key Vault

The [migration analysis §4.3](../../carlos_local_work_files/aws-to-azure-analysis.md) listed App Configuration, Key Vault, and Blob JSON as options. **Decision: use Azure Key Vault for the whole handover store** (both secret and non-secret values), to keep a single store and a single access model. This trades App Configuration's cheaper non-secret reads for simplicity and a uniform RBAC/audit surface.

### Granularity (chosen)

**One Key Vault per subscription / `account_type`** (e.g. one for `sandbox`, one for `production`). The environment is encoded in the **secret-name prefix**, not in a separate vault — mirroring how the AWS SSM prefix carried `${environment_name}`.

### Provisioning (chosen)

**Out-of-band**, same parity approach as [step 2 (remote-state-backend)](../remote-state-backend/README.md): the vault is created once via [bootstrap-keyvault.ps1](bootstrap-keyvault.ps1) (an `az` CLI helper, no Terraform state). Modules only **read/write secrets** in it; they do not manage the vault resource.

## AWS ↔ Azure mapping

| AWS (SSM Parameter Store) | Azure (Key Vault) |
|---|---|
| `aws_ssm_parameter` (type `String`) | `azurerm_key_vault_secret` |
| `aws_ssm_parameter` (type `SecureString`) | `azurerm_key_vault_secret` (every KV secret is encrypted at rest) |
| `data "aws_ssm_parameter"` | `data "azurerm_key_vault_secret"` |
| Path `/${env}/riai/network/vpc_id` | Secret name `${env}-riai-network-vpc-id` (see naming) |
| Serverless namespace (nothing to provision) | A **Key Vault resource** (provisioned out-of-band) |
| IAM policy on `ssm:GetParameter` / `PutParameter` | RBAC: **Key Vault Secrets Officer** (write) / **Key Vault Secrets User** (read) |
| `overwrite = true` | New secret **version** on each write (native) |
| SSM parameter versioning | Key Vault secret **versions** (native) |

## Secret naming convention

Key Vault secret names allow only `[0-9a-zA-Z-]` (no `/` or `_`), max 127 chars. The SSM path is therefore **flattened**: drop the leading `/`, replace `/` and `_` with `-`.

```
SSM:  /${environment_name}/riai/<category>/<key>
KV:   ${environment_name}-riai-<category>-<key>     # _ and / → -
```

Examples:

| AWS SSM path | Azure Key Vault secret name |
|---|---|
| `/devops18/riai/network/vpc_id` | `devops18-riai-network-vpc-id` |
| `/devops18/riai/eks/cluster_name` | `devops18-riai-eks-cluster-name` |
| `/devops18/riai/aurora/cluster_endpoint` | `devops18-riai-aurora-cluster-endpoint` |
| `/devops18/riai/aurora/master_password` | `devops18-riai-aurora-master-password` |

> Because all environments for an `account_type` share one vault, the `${environment_name}` prefix is what keeps `devops18` and `devops11` separate inside the same vault.

## Vault naming

Key Vault names are **globally unique, 3–24 chars, alphanumeric + hyphens, must start with a letter**. Recommended pattern (overridable):

```
<client_id>-<account_type>-kv      # e.g. riai-sandbox-kv, riai-production-kv
```

If the name collides globally, add a short org suffix (e.g. `riai-sandbox-kv01`).

## One-time creation (out-of-band)

### Prerequisites
1. `az login` with an identity holding **Contributor** (or **Owner**) on the subscription, plus **User Access Administrator** / **Owner** if you let the script assign RBAC.
2. Azure CLI installed.

### Run the helper

```powershell
./bootstrap-keyvault.ps1 `
  -AccountType    sandbox `
  -SubscriptionId 00000000-0000-0000-0000-000000000000 `
  -Location       westeurope `
  -ClientId       riai
```

The script creates (idempotently) the Resource Group + a hardened, **RBAC-authorized** Key Vault (soft-delete + purge protection on), and prints the Vault name + resource ID to feed downstream.

### Wire to iam-bootstrap

The GitHub Actions Service Principal already receives **Key Vault Secrets Officer** at subscription scope through iam-bootstrap's `enable_keyvault_access = true` (see [azure/iam-bootstrap/main.tf](../iam-bootstrap/main.tf)), so it can both **write outputs** and **read inputs**. To scope it tighter, set iam-bootstrap's `keyvault_ids = ["<vault resource ID>"]`.

## Reusable module pattern (replaces `ssm-outputs.tf` / `ssm-inputs.tf`)

Two drop-in templates establish the convention every module will follow during steps 4–8. They are **templates**, not active modules — copy them into a module and fill in the values when that module is migrated.

- [templates/kv-outputs.tf.example](templates/kv-outputs.tf.example) — Azure twin of `ssm-outputs.tf` (writes `azurerm_key_vault_secret`).
- [templates/kv-inputs.tf.example](templates/kv-inputs.tf.example) — Azure twin of `ssm-inputs.tf` (reads `data "azurerm_key_vault_secret"`).

Both rely on a shared secret-name builder so the flattening rule lives in one place:

```hcl
locals {
  # one vault per account_type; environment encoded in the secret prefix
  kv_prefix = "${var.environment_name}-${var.client_id}"

  # build a flattened KV secret name from a logical "<category>/<key>" path
  kv_name = { for k, path in local.kv_paths :
    k => replace(replace("${local.kv_prefix}-${path}", "/", "-"), "_", "-")
  }
}
```

### Validate-environment precheck

The AWS `validate-environment` step (which checks required SSM keys exist) becomes an `az keyvault secret show` existence check per required secret name, or a `data "azurerm_key_vault_secret"` with a `precondition`. This is documented here and implemented when the consuming workflows are ported.

## Security notes

- **RBAC authorization model** (`enable-rbac-authorization true`) — no legacy access policies; access is granted via the same RBAC roles used everywhere else.
- **Soft-delete + purge protection** are enabled so a deleted handover secret (or the whole vault) is recoverable.
- **Encrypted at rest** by default — every secret is the equivalent of an SSM `SecureString`, so the AWS `String` vs `SecureString` distinction disappears (all values are protected).
- **Least privilege**: downstream readers only need **Key Vault Secrets User**; only writers (upstream modules / CI SP) need **Key Vault Secrets Officer**.
- **Production hardening**: disable public network access and reach the vault via a **Private Endpoint** from the runner subnet.

## Manual az CLI equivalent

```bash
SUB=00000000-0000-0000-0000-000000000000
RG=riai-sandbox-kv-rg
KV=riai-sandbox-kv
LOC=westeurope

az account set --subscription "$SUB"
az group create --name "$RG" --location "$LOC"

az keyvault create \
  --name "$KV" --resource-group "$RG" --location "$LOC" \
  --enable-rbac-authorization true \
  --enable-purge-protection true \
  --retention-days 90

# write a handover value (new version on repeat)
az keyvault secret set --vault-name "$KV" \
  --name devops18-riai-network-vpc-id --value vnet-0123 --output none

# read it back
az keyvault secret show --vault-name "$KV" \
  --name devops18-riai-network-vpc-id --query value -o tsv
```

## Pending (not in this step)

- Porting each module's `ssm-outputs.tf` / `ssm-inputs.tf` to `kv-outputs.tf` / `kv-inputs.tf` happens **with each module's migration** (steps 4–8), using the templates here.
- The `validate-environment` precheck variant for Key Vault, wired into the Azure workflows when those are ported.
