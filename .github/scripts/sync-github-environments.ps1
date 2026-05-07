<#
.SYNOPSIS
    Synchronize GitHub Environment secrets and variables from source to target environment.

.DESCRIPTION
    This script synchronizes GitHub Environment configuration between two environments:
    - Variables: Automatically copied (values are readable via API)
    - Secrets: Listed only (values cannot be read via API, must be copied manually)
    
    Target environment name is automatically derived as: {SourceEnvironment}-plan

.PARAMETER Repository
    GitHub repository in format "owner/repo"

.PARAMETER SourceEnv
    Name of the source environment (e.g., "dev01")

.PARAMETER GithubToken
    GitHub Personal Access Token with admin:org permissions

.PARAMETER DryRun
    If true, only shows what would be changed without applying

.EXAMPLE
    $env:GITHUB_TOKEN = "ghp_xxxx"
    .\sync-github-environments.ps1 -SourceEnv "dev01"

.EXAMPLE
    .\sync-github-environments.ps1 -SourceEnv "dev01" -Repository "Accenture-NEU/312826_Infrastructure" -DryRun:$false

.NOTES
    Requires GitHub Token with admin:org permissions
    Target environment is automatically set to "{SourceEnv}-plan"
#>

param(
    [Parameter(Mandatory=$true)]
    [string]$SourceEnv,
    
    [string]$Repository = $env:GITHUB_REPOSITORY,
    [string]$GithubToken = $env:GITHUB_TOKEN,
    [switch]$DryRun = $false
)

# Automatically derive target environment name
$TargetEnv = "$SourceEnv-plan"

# Validate inputs
if (-not $Repository) {
    Write-Error "❌ Repository not specified. Set GITHUB_REPOSITORY environment variable or use -Repository parameter."
    exit 1
}

if (-not $GithubToken) {
    Write-Error "❌ GitHub Token not provided. Set GITHUB_TOKEN environment variable or use -GithubToken parameter."
    exit 1
}

# Setup API headers
$headers = @{
    "Accept" = "application/vnd.github+json"
    "Authorization" = "Bearer $GithubToken"
    "X-GitHub-Api-Version" = "2022-11-28"
}

$baseUrl = "https://api.github.com/repos/$Repository"

# Display header
Write-Host ""
Write-Host "╔═══════════════════════════════════════════════════════════╗" -ForegroundColor Cyan
Write-Host "║    GitHub Environment Synchronization Tool                ║" -ForegroundColor Cyan
Write-Host "╚═══════════════════════════════════════════════════════════╝" -ForegroundColor Cyan
Write-Host ""
Write-Host "📦 Repository:  $Repository" -ForegroundColor White
Write-Host "📂 Source Env:  $SourceEnv" -ForegroundColor Green
Write-Host "🎯 Target Env:  $TargetEnv" -ForegroundColor Yellow
Write-Host "🔧 Mode:        $(if ($DryRun) { 'DRY RUN (no changes)' } else { 'LIVE (will apply changes)' })" -ForegroundColor $(if ($DryRun) { 'Yellow' } else { 'Red' })
Write-Host ""
Write-Host "─────────────────────────────────────────────────────────────" -ForegroundColor Gray

# ============================================================================
# 1. SECRETS - List only (values cannot be read via API)
# ============================================================================
Write-Host ""
Write-Host "🔐 [Step 1/3] Checking Secrets..." -ForegroundColor Cyan
Write-Host ""

try {
    # Fetch source secrets
    $sourceSecretsResponse = Invoke-RestMethod -Uri "$baseUrl/environments/$SourceEnv/secrets" -Headers $headers -ErrorAction Stop
    $sourceSecretNames = $sourceSecretsResponse.secrets | Select-Object -ExpandProperty name | Sort-Object
    
    # Fetch target secrets
    try {
        $targetSecretsResponse = Invoke-RestMethod -Uri "$baseUrl/environments/$TargetEnv/secrets" -Headers $headers -ErrorAction Stop
        $targetSecretNames = $targetSecretsResponse.secrets | Select-Object -ExpandProperty name | Sort-Object
    } catch {
        if ($_.Exception.Response.StatusCode.Value__ -eq 404) {
            Write-Host "⚠️  Target environment '$TargetEnv' does not exist yet." -ForegroundColor Yellow
            Write-Host "   Create it at: https://github.com/$Repository/settings/environments" -ForegroundColor Gray
            $targetSecretNames = @()
        } else {
            throw
        }
    }
    
    Write-Host "📋 Secrets in $SourceEnv ($($sourceSecretNames.Count)):" -ForegroundColor White
    $sourceSecretNames | ForEach-Object { Write-Host "   ✓ $_" -ForegroundColor Gray }
    
    if ($targetSecretNames.Count -gt 0) {
        Write-Host ""
        Write-Host "📋 Secrets in $TargetEnv ($($targetSecretNames.Count)):" -ForegroundColor White
        $targetSecretNames | ForEach-Object { Write-Host "   ✓ $_" -ForegroundColor Gray }
    }
    
    # Find missing secrets
    $missingSecrets = $sourceSecretNames | Where-Object { $_ -notin $targetSecretNames }
    
    if ($missingSecrets.Count -eq 0) {
        Write-Host ""
        Write-Host "✅ All secrets are present in $TargetEnv" -ForegroundColor Green
    } else {
        Write-Host ""
        Write-Host "⚠️  Missing secrets in $TargetEnv ($($missingSecrets.Count)):" -ForegroundColor Red
        $missingSecrets | ForEach-Object { Write-Host "   ✗ $_" -ForegroundColor Red }
        Write-Host ""
        Write-Host "💡 Action Required: Secrets must be copied MANUALLY" -ForegroundColor Yellow
        Write-Host "   Secret values cannot be read via GitHub API for security reasons." -ForegroundColor Gray
        Write-Host "   URL: https://github.com/$Repository/settings/environments/$TargetEnv" -ForegroundColor Gray
    }
    
    # Find extra secrets
    $extraSecrets = $targetSecretNames | Where-Object { $_ -notin $sourceSecretNames }
    if ($extraSecrets.Count -gt 0) {
        Write-Host ""
        Write-Host "ℹ️  Extra secrets in $TargetEnv (not in $SourceEnv):" -ForegroundColor Cyan
        $extraSecrets | ForEach-Object { Write-Host "   + $_" -ForegroundColor Cyan }
    }
    
} catch {
    Write-Host "❌ Error checking secrets: $_" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit 1
}

# ============================================================================
# 2. VARIABLES - Automatically synchronize (values ARE readable via API)
# ============================================================================
Write-Host ""
Write-Host "─────────────────────────────────────────────────────────────" -ForegroundColor Gray
Write-Host ""
Write-Host "🔧 [Step 2/3] Synchronizing Variables..." -ForegroundColor Cyan
Write-Host ""

try {
    # Fetch source variables
    $sourceVarsResponse = Invoke-RestMethod -Uri "$baseUrl/environments/$SourceEnv/variables" -Headers $headers -ErrorAction Stop
    $sourceVariables = $sourceVarsResponse.variables
    
    Write-Host "📋 Variables in $SourceEnv ($($sourceVariables.Count)):" -ForegroundColor White
    if ($sourceVariables.Count -eq 0) {
        Write-Host "   (none)" -ForegroundColor Gray
    } else {
        $sourceVariables | ForEach-Object { 
            Write-Host "   $($_.name) = $($_.value)" -ForegroundColor Gray 
        }
    }
    
    # Fetch target variables
    try {
        $targetVarsResponse = Invoke-RestMethod -Uri "$baseUrl/environments/$TargetEnv/variables" -Headers $headers -ErrorAction Stop
        $targetVariables = $targetVarsResponse.variables
    } catch {
        if ($_.Exception.Response.StatusCode.Value__ -eq 404) {
            Write-Host ""
            Write-Host "⚠️  Target environment '$TargetEnv' does not exist. Cannot sync variables." -ForegroundColor Yellow
            $targetVariables = @()
        } else {
            throw
        }
    }
    
    # Compare and sync
    $syncActions = @()
    
    foreach ($sourceVar in $sourceVariables) {
        $targetVar = $targetVariables | Where-Object { $_.name -eq $sourceVar.name }
        
        if (-not $targetVar) {
            # Variable missing in target
            $syncActions += @{
                Action = "CREATE"
                Name = $sourceVar.name
                Value = $sourceVar.value
            }
        } elseif ($targetVar.value -ne $sourceVar.value) {
            # Variable exists but value differs
            $syncActions += @{
                Action = "UPDATE"
                Name = $sourceVar.name
                OldValue = $targetVar.value
                NewValue = $sourceVar.value
            }
        }
    }
    
    if ($syncActions.Count -eq 0) {
        Write-Host ""
        Write-Host "✅ All variables are already in sync" -ForegroundColor Green
    } else {
        Write-Host ""
        Write-Host "🔄 Variables to sync ($($syncActions.Count)):" -ForegroundColor Yellow
        Write-Host ""
        
        foreach ($action in $syncActions) {
            if ($action.Action -eq "CREATE") {
                Write-Host "   [+] CREATE: $($action.Name) = $($action.Value)" -ForegroundColor Green
                
                if (-not $DryRun) {
                    try {
                        $body = @{
                            name = $action.Name
                            value = $action.Value
                        } | ConvertTo-Json
                        
                        Invoke-RestMethod -Method POST `
                            -Uri "$baseUrl/environments/$TargetEnv/variables" `
                            -Headers $headers `
                            -Body $body `
                            -ContentType "application/json" | Out-Null
                        
                        Write-Host "       ✓ Created successfully" -ForegroundColor Green
                    } catch {
                        Write-Host "       ✗ Failed to create: $_" -ForegroundColor Red
                    }
                }
                
            } elseif ($action.Action -eq "UPDATE") {
                Write-Host "   [~] UPDATE: $($action.Name)" -ForegroundColor Yellow
                Write-Host "       Old: $($action.OldValue)" -ForegroundColor Red
                Write-Host "       New: $($action.NewValue)" -ForegroundColor Green
                
                if (-not $DryRun) {
                    try {
                        $body = @{
                            name = $action.Name
                            value = $action.NewValue
                        } | ConvertTo-Json
                        
                        Invoke-RestMethod -Method PATCH `
                            -Uri "$baseUrl/environments/$TargetEnv/variables/$($action.Name)" `
                            -Headers $headers `
                            -Body $body `
                            -ContentType "application/json" | Out-Null
                        
                        Write-Host "       ✓ Updated successfully" -ForegroundColor Green
                    } catch {
                        Write-Host "       ✗ Failed to update: $_" -ForegroundColor Red
                    }
                }
            }
        }
        
        if ($DryRun) {
            Write-Host ""
            Write-Host "💡 This was a DRY RUN. Run with -DryRun:`$false to apply changes." -ForegroundColor Yellow
        }
    }
    
} catch {
    Write-Host "❌ Error syncing variables: $_" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
}

# ============================================================================
# 3. SUMMARY
# ============================================================================
Write-Host ""
Write-Host "─────────────────────────────────────────────────────────────" -ForegroundColor Gray
Write-Host ""
Write-Host "📊 [Step 3/3] Summary" -ForegroundColor Cyan
Write-Host ""
Write-Host "╔═══════════════════════════════════════════════════════════╗" -ForegroundColor White
Write-Host "║  Synchronization Complete                                 ║" -ForegroundColor White
Write-Host "╠═══════════════════════════════════════════════════════════╣" -ForegroundColor White
Write-Host "║  ✓ Secrets:   Listed (manual copy required)              ║" -ForegroundColor Gray
Write-Host "║  ✓ Variables: $(if ($DryRun) { 'Checked (dry run)' } else { 'Synchronized        ' })                    ║" -ForegroundColor Gray
Write-Host "╚═══════════════════════════════════════════════════════════╝" -ForegroundColor White
Write-Host ""

if ($missingSecrets.Count -gt 0) {
    Write-Host "⚠️  REMINDER: $($missingSecrets.Count) secrets still need manual copying!" -ForegroundColor Yellow
    Write-Host ""
}

# Exit with appropriate code
if ($missingSecrets.Count -gt 0) {
    exit 2  # Secrets need manual intervention
} else {
    exit 0  # Success
}
