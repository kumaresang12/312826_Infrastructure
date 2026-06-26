<#
.SYNOPSIS
    One-time, out-of-band creation of the Azure OpenTofu/Terraform remote-state
    backend (Storage Account + Blob container).

.DESCRIPTION
    Azure parity for the AWS S3 state backend, which is created out-of-band and
    only referenced via GitHub repository variables. This script is NOT
    Terraform — it manages no state. It idempotently creates:
      - Resource Group
      - Hardened Storage Account (keyless / Entra ID auth, TLS 1.2,
        blob versioning + soft delete, GRS)
      - "tfstate" Blob container

    It then prints the three GitHub repository variables to set and the Storage
    Account resource ID to feed into iam-bootstrap's
    terraform_state_storage_account_ids.

.PARAMETER AccountType
    production | staging | engineering | sandbox. Used to derive default names.

.PARAMETER SubscriptionId
    Target Azure subscription. If omitted, the current az context is used.

.PARAMETER Location
    Azure region (e.g. westeurope).

.PARAMETER ClientId
    Short product identifier feeding the Storage Account name (default: riai).

.PARAMETER StorageAccountName
    Explicit Storage Account name (3-24 lowercase alphanumeric). If omitted, it
    is derived as "<ClientId>tfstate<AccountType>" truncated to 24 chars.

.PARAMETER ResourceGroupName
    Explicit Resource Group name. If omitted: "<ClientId>-<AccountType>-tfstate-rg".

.PARAMETER ContainerName
    Blob container name (default: tfstate).

.PARAMETER ReplicationSku
    Storage redundancy SKU (default: Standard_GRS).

.PARAMETER GrantDeployerAccess
    Also assign 'Storage Blob Data Contributor' on the new account to the
    identity running this script (handy before keys are disabled).

.EXAMPLE
    ./bootstrap-backend.ps1 -AccountType sandbox -SubscriptionId 0000... -Location westeurope
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('production', 'staging', 'engineering', 'sandbox')]
    [string]$AccountType,

    [Parameter(Mandatory = $false)]
    [string]$SubscriptionId = '',

    [Parameter(Mandatory = $true)]
    [string]$Location,

    [Parameter(Mandatory = $false)]
    [ValidatePattern('^[a-z0-9]{1,12}$')]
    [string]$ClientId = 'riai',

    [Parameter(Mandatory = $false)]
    [string]$StorageAccountName = '',

    [Parameter(Mandatory = $false)]
    [string]$ResourceGroupName = '',

    [Parameter(Mandatory = $false)]
    [string]$ContainerName = 'tfstate',

    [Parameter(Mandatory = $false)]
    [ValidateSet('Standard_LRS', 'Standard_ZRS', 'Standard_GRS', 'Standard_RAGRS', 'Standard_GZRS', 'Standard_RAGZRS')]
    [string]$ReplicationSku = 'Standard_GRS',

    [Parameter(Mandatory = $false)]
    [switch]$GrantDeployerAccess
)

$ErrorActionPreference = 'Stop'

function Require-Az {
    if (-not (Get-Command az -ErrorAction SilentlyContinue)) {
        throw "Azure CLI ('az') is not installed or not on PATH."
    }
}

Require-Az

# ---------------------------------------------------------------------------
# Derive names
# ---------------------------------------------------------------------------
if ([string]::IsNullOrWhiteSpace($StorageAccountName)) {
    $raw = ("{0}tfstate{1}" -f $ClientId, $AccountType).ToLower()
    $raw = ($raw -replace '[^a-z0-9]', '')
    $StorageAccountName = $raw.Substring(0, [Math]::Min(24, $raw.Length))
}
if ($StorageAccountName.Length -lt 3 -or $StorageAccountName.Length -gt 24 -or $StorageAccountName -notmatch '^[a-z0-9]+$') {
    throw "Derived StorageAccountName '$StorageAccountName' is invalid (must be 3-24 lowercase alphanumeric)."
}

if ([string]::IsNullOrWhiteSpace($ResourceGroupName)) {
    $ResourceGroupName = "{0}-{1}-tfstate-rg" -f $ClientId, $AccountType
}

# ---------------------------------------------------------------------------
# Select subscription
# ---------------------------------------------------------------------------
if (-not [string]::IsNullOrWhiteSpace($SubscriptionId)) {
    Write-Host "=> Setting subscription: $SubscriptionId"
    az account set --subscription $SubscriptionId | Out-Null
}
$SubscriptionId = (az account show --query id -o tsv)

Write-Host ""
Write-Host "============================================================"
Write-Host " Azure Remote State Backend - one-time bootstrap"
Write-Host "============================================================"
Write-Host "  Account Type:     $AccountType"
Write-Host "  Subscription:     $SubscriptionId"
Write-Host "  Location:         $Location"
Write-Host "  Resource Group:   $ResourceGroupName"
Write-Host "  Storage Account:  $StorageAccountName"
Write-Host "  Container:        $ContainerName"
Write-Host "  Replication:      $ReplicationSku"
Write-Host "============================================================"
Write-Host ""

# ---------------------------------------------------------------------------
# Resource Group
# ---------------------------------------------------------------------------
Write-Host "=> Ensuring resource group..."
az group create --name $ResourceGroupName --location $Location --output none

# ---------------------------------------------------------------------------
# Storage Account (hardened, keyless)
# ---------------------------------------------------------------------------
Write-Host "=> Ensuring storage account..."
az storage account create `
    --name $StorageAccountName `
    --resource-group $ResourceGroupName `
    --location $Location `
    --sku $ReplicationSku `
    --kind StorageV2 `
    --min-tls-version TLS1_2 `
    --https-only true `
    --allow-blob-public-access false `
    --allow-shared-key-access false `
    --output none

Write-Host "=> Configuring blob versioning + soft delete..."
az storage account blob-service-properties update `
    --account-name $StorageAccountName `
    --resource-group $ResourceGroupName `
    --enable-versioning true `
    --enable-delete-retention true --delete-retention-days 30 `
    --enable-container-delete-retention true --container-delete-retention-days 30 `
    --output none

# ---------------------------------------------------------------------------
# Optional: grant the current deployer data-plane access (keyless)
# ---------------------------------------------------------------------------
$saId = (az storage account show --name $StorageAccountName --resource-group $ResourceGroupName --query id -o tsv)

if ($GrantDeployerAccess) {
    Write-Host "=> Granting 'Storage Blob Data Contributor' to current identity..."
    $deployerId = (az ad signed-in-user show --query id -o tsv 2>$null)
    if ([string]::IsNullOrWhiteSpace($deployerId)) {
        # Fall back to the SP object id when running as a service principal
        $deployerId = (az account show --query user.name -o tsv)
    }
    az role assignment create `
        --assignee-object-id $deployerId `
        --assignee-principal-type User `
        --role "Storage Blob Data Contributor" `
        --scope $saId --output none 2>$null
    Write-Host "   (Allow a minute for RBAC propagation before the next step.)"
}

# ---------------------------------------------------------------------------
# Blob container (created via AAD login, no account key)
# ---------------------------------------------------------------------------
Write-Host "=> Ensuring blob container '$ContainerName'..."
az storage container create `
    --name $ContainerName `
    --account-name $StorageAccountName `
    --auth-mode login `
    --output none

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
$acUpper = $AccountType.ToUpper()
Write-Host ""
Write-Host "============================================================"
Write-Host " Backend ready. Next steps:"
Write-Host "============================================================"
Write-Host ""
Write-Host " 1. Set these GitHub repository variables:"
Write-Host ""
Write-Host "      OT_BACKEND_STORAGE_ACCOUNT_$acUpper = $StorageAccountName"
Write-Host "      OT_BACKEND_CONTAINER_$acUpper       = $ContainerName"
Write-Host "      OT_BACKEND_RG_$acUpper              = $ResourceGroupName"
Write-Host ""
Write-Host " 2. Feed this Storage Account ID into iam-bootstrap:"
Write-Host ""
Write-Host "      terraform_state_storage_account_ids = ["
Write-Host "        `"$saId`""
Write-Host "      ]"
Write-Host ""
Write-Host " 3. Initialize a module against the backend:"
Write-Host ""
Write-Host "      tofu init \"
Write-Host "        -backend-config=`"resource_group_name=$ResourceGroupName`" \"
Write-Host "        -backend-config=`"storage_account_name=$StorageAccountName`" \"
Write-Host "        -backend-config=`"container_name=$ContainerName`" \"
Write-Host "        -backend-config=`"key=<application>_<environment>.tfstate`" \"
Write-Host "        -backend-config=`"use_azuread_auth=true`""
Write-Host ""
Write-Host "============================================================"
