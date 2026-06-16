# Remote State Backend (Azure)

Azure equivalent of the AWS S3 remote-state backend. This is **step 2** of the migration, done right after [`azure/iam-bootstrap`](../iam-bootstrap/README.md).

## Design decision: parity with AWS (no Terraform module)

In AWS the state backend is **not** managed by Terraform/OpenTofu. The S3 bucket is assumed to already exist and is referenced only through GitHub repository variables (`OT_BACKEND_BUCKET_<ACCOUNT_NAME>`, optionally `OT_BACKEND_REGION_<ACCOUNT>`), which the [opentofu-init action](../../.github/actions/opentofu-init/action.yml) consumes at `tofu init` time. There is no `aws/remote-state-backend/` module — the bucket is created out-of-band.

To keep parity, the Azure backend is handled the same way:

- The **Storage Account + Blob container are created once, out-of-band** (not managed as Terraform state — avoiding the chicken-and-egg problem of a module that manages the backend it lives in).
- They are then referenced through GitHub repository variables and consumed by an Azure variant of `opentofu-init`.

A convenience script, [bootstrap-backend.ps1](bootstrap-backend.ps1), performs the one-time `az` CLI creation. It is **not** Terraform and does not create or store any state.

## AWS ↔ Azure mapping

| AWS | Azure |
|---|---|
| S3 bucket (`OT_BACKEND_BUCKET_<ACCOUNT>`) | **Storage Account** + **Blob container** |
| `OT_BACKEND_REGION_<ACCOUNT>` / `AWS_REGION` | `OT_BACKEND_RG_<ACCOUNT>` location (region of the RG/SA) |
| DynamoDB state-lock table | **Native Blob lease lock** (no separate resource) |
| S3 SSE encryption (`encrypt=true`) | Storage Service Encryption (always on) |
| S3 bucket versioning | **Blob versioning** + **soft delete** |
| `backend "s3" { … }` | `backend "azurerm" { … }` with `use_azuread_auth = true` / `use_oidc = true` |
| IAM access to the bucket | **RBAC** `Storage Blob Data Contributor` (keyless Entra ID auth) |

## Required GitHub repository variables

Set these per account/subscription (Azure equivalents of `OT_BACKEND_BUCKET_<ACCOUNT_NAME>`), where `<ACCOUNT_NAME>` is `SANDBOX`, `STAGING`, `ENGINEERING`, or `PRODUCTION`:

| Variable | Description | Example |
|---|---|---|
| `OT_BACKEND_STORAGE_ACCOUNT_<ACCOUNT_NAME>` | State Storage Account name | `riaitfstatesandbox` |
| `OT_BACKEND_CONTAINER_<ACCOUNT_NAME>` | Blob container holding the `.tfstate` files | `tfstate` |
| `OT_BACKEND_RG_<ACCOUNT_NAME>` | Resource Group of the Storage Account | `riai-sandbox-tfstate-rg` |

The GitHub Actions Service Principal created by [`azure/iam-bootstrap`](../iam-bootstrap/README.md) is granted `Storage Blob Data Contributor` on this Storage Account through its `terraform_state_storage_account_ids` variable — pass the Storage Account resource ID printed by the bootstrap script.

## Naming

Storage Account names are **globally unique, 3–24 chars, lowercase letters and digits only** (no hyphens), so they cannot follow the hyphenated `${env}-${client}-${type}` convention used elsewhere. Recommended pattern:

```
<client_id>tfstate<account_type>   → truncated to 24 chars
```

Examples (with `client_id = "riai"`): `riaitfstatesandbox`, `riaitfstatestaging`, `riaitfstateengineering`, `riaitfstateproduction`. The Resource Group follows the normal convention: `<client_id>-<account_type>-tfstate-rg`.

## One-time creation (out-of-band)

### Prerequisites

1. `az login` with an identity holding **Contributor** (or **Owner**) on the target subscription, plus **User Access Administrator** (or **Owner**) if you let the script assign the RBAC role.
2. Azure CLI installed.

### Run the helper

```powershell
./bootstrap-backend.ps1 `
  -AccountType   sandbox `
  -SubscriptionId 00000000-0000-0000-0000-000000000000 `
  -Location      westeurope `
  -ClientId      riai
```

The script creates (idempotently): the Resource Group, the hardened Storage Account (keyless / Entra ID auth, TLS 1.2, blob versioning + soft delete), and the `tfstate` container. It prints the three repository-variable values and the Storage Account resource ID to feed into iam-bootstrap.

> You can also run the equivalent raw `az` commands shown in the [Manual az CLI](#manual-az-cli-equivalent) section if you prefer not to use the script.

## Initializing a module against this backend

This is the Azure replacement for the AWS [`opentofu-init`](../../.github/actions/opentofu-init/action.yml) `-backend-config="bucket=…"` / `region` / `encrypt=true` flags. State key keeps the same `${application}_${environment}.tfstate` pattern.

```bash
tofu init \
  -backend-config="resource_group_name=<OT_BACKEND_RG_*>" \
  -backend-config="storage_account_name=<OT_BACKEND_STORAGE_ACCOUNT_*>" \
  -backend-config="container_name=<OT_BACKEND_CONTAINER_*>" \
  -backend-config="key=<application>_<environment>.tfstate" \
  -backend-config="use_azuread_auth=true" \
  -backend-config="use_oidc=true"
```

Each downstream module declares an empty `backend "azurerm" {}` (see [azure/iam-bootstrap/rai_specific.tf](../iam-bootstrap/rai_specific.tf)); the values above are supplied at init time.

> **Pending:** an Azure variant of the `opentofu-init` composite action (`-backend-config` for `azurerm` instead of `s3`). It is tracked with the other workflow/action ports and is **not** created in this step.

## Manual az CLI equivalent

```bash
SUB=00000000-0000-0000-0000-000000000000
RG=riai-sandbox-tfstate-rg
SA=riaitfstatesandbox
LOC=westeurope

az account set --subscription "$SUB"

az group create --name "$RG" --location "$LOC"

az storage account create \
  --name "$SA" --resource-group "$RG" --location "$LOC" \
  --sku Standard_GRS --kind StorageV2 \
  --min-tls-version TLS1_2 \
  --https-only true \
  --allow-blob-public-access false \
  --allow-shared-key-access false

az storage account blob-service-properties update \
  --account-name "$SA" \
  --enable-versioning true \
  --enable-delete-retention true --delete-retention-days 30 \
  --enable-container-delete-retention true --container-delete-retention-days 30

# Container creation uses the AAD login (no account key)
az storage container create \
  --name tfstate --account-name "$SA" --auth-mode login
```

## Security notes

- **Keyless by default** (`--allow-shared-key-access false`): identities must hold `Storage Blob Data Contributor`; the backend uses `use_azuread_auth = true` (no storage keys in CI).
- **Production hardening:** disable public network access and reach the account via a **Private Endpoint** from a self-hosted runner subnet.
- **Recoverability:** blob versioning + soft delete protect against accidental state corruption; `GRS` protects against a regional incident.
