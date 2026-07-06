<#
.SYNOPSIS
    One-time, out-of-band creation of the Azure Key Vault used as the
    cross-pipeline handover store (Azure replacement for AWS SSM Parameter
    Store).

.DESCRIPTION
    Azure parity for the AWS SSM Parameter Store handover pattern. SSM is a
    serverless namespace with nothing to provision; Key Vault is a resource,
    so it is created once, out-of-band, exactly like the step-2 state backend.
    This script is NOT Terraform — it manages no state. It idempotently
    creates:
      - Resource Group
      - Hardened, RBAC-authorized Key Vault (soft-delete + purge protection)

    Granularity: ONE vault per subscription / account_type. The environment is
    encoded in each secret-name prefix (e.g. devops03-riai-network-vpc-id),
    NOT in a separate vault.

    It prints the Vault name + resource ID. Feed the resource ID into
    iam-bootstrap's keyvault_ids to scope the GitHub Actions SP's
    'Key Vault Secrets Officer' role to this vault.

.PARAMETER AccountType
    production | staging | engineering | sandbox. Used to derive default names.

.PARAMETER SubscriptionId
    Target Azure subscription. If omitted, the current az context is used.

.PARAMETER Location
    Azure region (e.g. westeurope).

.PARAMETER ClientId
    Short product identifier feeding the vault name (default: riai).

.PARAMETER VaultName
    Explicit Key Vault name (3-24 chars, alphanumeric + hyphens, start with a
    letter, GLOBALLY UNIQUE). If omitted: "<ClientId>-<AccountType>-kv".

.PARAMETER ResourceGroupName
    Explicit Resource Group name. If omitted: "<ClientId>-<AccountType>-kv-rg".

.PARAMETER RetentionDays
    Soft-delete retention in days (7-90, default 90).

.PARAMETER GrantDeployerAccess
    Also assign 'Key Vault Secrets Officer' on the new vault to the identity
    running this script (handy for a first manual seed of secrets).

.EXAMPLE
    ./bootstrap-keyvault.ps1 -AccountType sandbox -SubscriptionId 0000... -Location westeurope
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
    [string]$VaultName = '',

    [Parameter(Mandatory = $false)]
    [string]$ResourceGroupName = '',

    [Parameter(Mandatory = $false)]
    [ValidateRange(7, 90)]
    [int]$RetentionDays = 90,

    [Parameter(Mandatory = $false)]
    [switch]$GrantDeployerAccess
)

$ErrorActionPreference = 'Stop'

if (-not (Get-Command az -ErrorAction SilentlyContinue)) {
    throw "Azure CLI ('az') is not installed or not on PATH."
}

# ---------------------------------------------------------------------------
# Derive names
# ---------------------------------------------------------------------------
if ([string]::IsNullOrWhiteSpace($VaultName)) {
    $VaultName = "{0}-{1}-kv" -f $ClientId, $AccountType
}
if ($VaultName.Length -lt 3 -or $VaultName.Length -gt 24 -or $VaultName -notmatch '^[a-zA-Z][a-zA-Z0-9-]*$') {
    throw "VaultName '$VaultName' is invalid (3-24 chars, alphanumeric/hyphen, must start with a letter)."
}

if ([string]::IsNullOrWhiteSpace($ResourceGroupName)) {
    $ResourceGroupName = "{0}-{1}-kv-rg" -f $ClientId, $AccountType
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
Write-Host " Azure Key Vault handover store - one-time bootstrap"
Write-Host "============================================================"
Write-Host "  Account Type:     $AccountType"
Write-Host "  Subscription:     $SubscriptionId"
Write-Host "  Location:         $Location"
Write-Host "  Resource Group:   $ResourceGroupName"
Write-Host "  Key Vault:        $VaultName"
Write-Host "  Retention (days): $RetentionDays"
Write-Host "============================================================"
Write-Host ""

# ---------------------------------------------------------------------------
# Resource Group
# ---------------------------------------------------------------------------
Write-Host "=> Ensuring resource group..."
az group create --name $ResourceGroupName --location $Location --output none

# ---------------------------------------------------------------------------
# Key Vault (RBAC-authorized, soft-delete + purge protection)
# ---------------------------------------------------------------------------
Write-Host "=> Ensuring key vault..."
az keyvault create `
    --name $VaultName `
    --resource-group $ResourceGroupName `
    --location $Location `
    --enable-rbac-authorization true `
    --enable-purge-protection true `
    --retention-days $RetentionDays `
    --output none

$kvId = (az keyvault show --name $VaultName --resource-group $ResourceGroupName --query id -o tsv)

# ---------------------------------------------------------------------------
# Optional: grant the current deployer secrets access
# ---------------------------------------------------------------------------
if ($GrantDeployerAccess) {
    Write-Host "=> Granting 'Key Vault Secrets Officer' to current identity..."
    $deployerId = (az ad signed-in-user show --query id -o tsv 2>$null)
    if ([string]::IsNullOrWhiteSpace($deployerId)) {
        $deployerId = (az account show --query user.name -o tsv)
    }
    az role assignment create `
        --assignee-object-id $deployerId `
        --assignee-principal-type User `
        --role "Key Vault Secrets Officer" `
        --scope $kvId --output none 2>$null
    Write-Host "   (Allow a minute for RBAC propagation before seeding secrets.)"
}

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
Write-Host ""
Write-Host "============================================================"
Write-Host " Key Vault ready. Next steps:"
Write-Host "============================================================"
Write-Host ""
Write-Host " 1. (Optional) Scope the GitHub Actions SP to THIS vault in"
Write-Host "    iam-bootstrap (otherwise it already has subscription-wide"
Write-Host "    'Key Vault Secrets Officer' via enable_keyvault_access):"
Write-Host ""
Write-Host "      keyvault_ids = ["
Write-Host "        `"$kvId`""
Write-Host "      ]"
Write-Host ""
Write-Host " 2. Modules read/write handover values as secrets named:"
Write-Host ""
Write-Host "      <environment>-$ClientId-<category>-<key>"
Write-Host "      e.g. devops03-$ClientId-network-vpc-id"
Write-Host ""
Write-Host " 3. Pass the vault name to modules (kv-inputs/kv-outputs):"
Write-Host ""
Write-Host "      key_vault_name = `"$VaultName`""
Write-Host ""
Write-Host "============================================================"
