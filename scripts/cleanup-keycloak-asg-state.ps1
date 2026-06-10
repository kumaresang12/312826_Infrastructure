<#
.SYNOPSIS
    Pre-flight check for Keycloak deployment - validates ASG attachment state
    
.DESCRIPTION
    Checks if the ASG referenced in aws_autoscaling_attachment.keycloak[0]
    still exists in AWS. If not, removes it from state to allow Terraform
    to recreate it with the current ASG. This prevents 503 errors during
    plan/apply when Foundation has recreated the EKS node group.
    
    This script is designed to run automatically in the deployment pipeline
    BEFORE tofu plan/apply.
    
.PARAMETER WorkingDirectory
    The working directory containing the Terraform configuration (default: aws/keycloak)
    
.EXAMPLE
    .\scripts\cleanup-keycloak-asg-state.ps1
    .\scripts\cleanup-keycloak-asg-state.ps1 -WorkingDirectory "aws/keycloak"
#>

param(
    [string]$WorkingDirectory = "aws/keycloak"
)

$ErrorActionPreference = "Stop"

Write-Host "🔍 Keycloak Pre-Flight Check: Validating ASG attachment state" -ForegroundColor Cyan

$keycloakPath = Join-Path $PSScriptRoot "..\$WorkingDirectory"

if (-not (Test-Path $keycloakPath)) {
    Write-Host "❌ Working directory not found: $keycloakPath" -ForegroundColor Red
    exit 1
}

Push-Location $keycloakPath

try {
    # Check if attachment exists in Terraform state
    Write-Host "Checking Terraform state for ASG attachment..." -ForegroundColor Gray
    $stateCheck = tofu state list 2>&1 | Select-String 'aws_autoscaling_attachment.keycloak\[0\]'
    
    if (-not $stateCheck) {
        Write-Host "✓ No ASG attachment in state - this is a fresh deployment" -ForegroundColor Green
        exit 0
    }
    
    # Get the current attachment from state
    Write-Host "Reading attachment details from state..." -ForegroundColor Gray
    $stateOutput = tofu state show 'aws_autoscaling_attachment.keycloak[0]' 2>&1
    
    if ($LASTEXITCODE -ne 0) {
        # State show failed - attachment might already be removed or invalid
        Write-Host "⚠️  Could not read attachment from state (may already be cleaned up)" -ForegroundColor Yellow
        exit 0
    }
    
    # Extract ASG name from state
    $asgMatch = $stateOutput | Select-String 'autoscaling_group_name\s*=\s*"([^"]+)"'
    if (-not $asgMatch) {
        Write-Host "⚠️  Could not parse ASG name from state" -ForegroundColor Yellow
        exit 0
    }
    
    $stateAsgName = $asgMatch.Matches.Groups[1].Value
    Write-Host "State references ASG: $stateAsgName" -ForegroundColor Gray
    
    # Check if this ASG still exists in AWS
    Write-Host "Verifying ASG exists in AWS..." -ForegroundColor Gray
    $asgCheck = aws autoscaling describe-auto-scaling-groups `
        --auto-scaling-group-names $stateAsgName `
        --query 'AutoScalingGroups[0].AutoScalingGroupName' `
        --output text 2>&1
    
    if ($LASTEXITCODE -ne 0 -or $asgCheck -eq 'None' -or [string]::IsNullOrWhiteSpace($asgCheck)) {
        # ASG no longer exists - remove stale attachment from state
        Write-Host "" -ForegroundColor Yellow
        Write-Host "⚠️  ASG no longer exists in AWS!" -ForegroundColor Yellow
        Write-Host "This typically happens after Foundation recreates the EKS node group" -ForegroundColor Yellow
        Write-Host "" -ForegroundColor Yellow
        Write-Host "Removing stale attachment from Terraform state..." -ForegroundColor Yellow
        
        tofu state rm 'aws_autoscaling_attachment.keycloak[0]' 2>&1 | Out-Null
        
        if ($LASTEXITCODE -eq 0) {
            Write-Host "✓ Stale attachment removed from state successfully" -ForegroundColor Green
            Write-Host "Terraform will now recreate the attachment with the current ASG" -ForegroundColor Green
        } else {
            Write-Host "❌ Failed to remove attachment from state" -ForegroundColor Red
            exit 1
        }
    } else {
        Write-Host "✓ ASG still exists in AWS - state is current" -ForegroundColor Green
    }
    
} catch {
    Write-Host "❌ Pre-flight check failed: $_" -ForegroundColor Red
    exit 1
} finally {
    Pop-Location
}

Write-Host "" -ForegroundColor Green
Write-Host "✓ Pre-flight check complete - proceeding with deployment" -ForegroundColor Green
