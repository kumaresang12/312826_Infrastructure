<#
.SYNOPSIS
    Cleans up stale Keycloak ASG attachment from Terraform state
    
.DESCRIPTION
    Checks if the ASG referenced in aws_autoscaling_attachment.keycloak[0]
    still exists in AWS. If not, removes the attachment from state to allow
    Terraform to recreate it with the new ASG.
    
.PARAMETER Environment
    The environment name (e.g., devops14)
    
.EXAMPLE
    .\cleanup-stale-keycloak-state.ps1 -Environment devops14
#>

param(
    [Parameter(Mandatory=$true)]
    [string]$Environment
)

$ErrorActionPreference = "Stop"

Write-Host "🔍 Checking Keycloak ASG attachment state for environment: $Environment" -ForegroundColor Cyan

# Navigate to the keycloak component directory
$keycloakPath = Join-Path $PSScriptRoot "..\aws\keycloak"
Push-Location $keycloakPath

try {
    # Check if the attachment exists in state
    $stateShow = tofu state show 'aws_autoscaling_attachment.keycloak[0]' 2>&1
    
    if ($LASTEXITCODE -ne 0) {
        Write-Host "✓ No ASG attachment found in state - nothing to clean up" -ForegroundColor Green
        return
    }
    
    # Extract the ASG name from state
    $stateAsgName = $stateShow | Select-String 'autoscaling_group_name\s*=\s*"([^"]+)"' | 
        ForEach-Object { $_.Matches.Groups[1].Value }
    
    if (-not $stateAsgName) {
        Write-Host "⚠️  Could not extract ASG name from state" -ForegroundColor Yellow
        return
    }
    
    Write-Host "State references ASG: $stateAsgName" -ForegroundColor Gray
    
    # Check if this ASG still exists in AWS
    $asgExists = aws autoscaling describe-auto-scaling-groups `
        --auto-scaling-group-names $stateAsgName `
        --query 'AutoScalingGroups[0].AutoScalingGroupName' `
        --output text 2>&1
    
    if ($LASTEXITCODE -ne 0 -or $asgExists -eq 'None' -or [string]::IsNullOrWhiteSpace($asgExists)) {
        Write-Host "⚠️  ASG no longer exists in AWS!" -ForegroundColor Yellow
        Write-Host "Removing stale attachment from Terraform state..." -ForegroundColor Yellow
        
        tofu state rm 'aws_autoscaling_attachment.keycloak[0]'
        
        if ($LASTEXITCODE -eq 0) {
            Write-Host "✓ Stale attachment removed from state successfully" -ForegroundColor Green
            Write-Host "Terraform will recreate the attachment with the current ASG" -ForegroundColor Green
        } else {
            Write-Host "❌ Failed to remove attachment from state" -ForegroundColor Red
            exit 1
        }
    } else {
        Write-Host "✓ ASG still exists in AWS - state is current" -ForegroundColor Green
    }
    
} finally {
    Pop-Location
}
