<#
.SYNOPSIS
    Updates ECS task definitions with new container images and deploys the updated services.

.DESCRIPTION
    This script updates the container images for ih-agents ECS services:
    - ih-agent-deployer -> reinvention-ai/ih-agents-code-deployer
    - ih-agent-builder -> reinvention-ai/ih-agents-ecs-codebuilder
    - All others -> reinvention-ai/ih-agents-multi-agent
    
    It retrieves the current task definition, updates the image, registers a new revision,
    and updates the ECS service to use the new task definition.

.PARAMETER Environment
    The environment name (e.g., demo01, demo02). Used as prefix for resource names
    and as image tag.

.PARAMETER ImageTag
    Optional image tag. Defaults to the environment name.

.PARAMETER DryRun
    If specified, only prints what would be done without making changes.

.EXAMPLE
    .\update-images.ps1 -Environment demo01
    Updates all services in demo01-ih-agents cluster with 'latest' tagged images.

.EXAMPLE
    .\update-images.ps1 -Environment demo01 -ImageTag v1.2.3
    Updates all services with 'v1.2.3' tagged images.

.EXAMPLE
    .\update-images.ps1 -Environment demo01 -DryRun
    Shows what would be updated without making changes.

.NOTES
    Author: Generated for eloy.domingo
    Date: 2026-06-09
    Requires: AWS CLI v2, PowerShell 7+
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Environment,
    
    [string]$ImageTag,
    
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"

# =============================================================================
# Configuration
# =============================================================================

# Use 'latest' as default image tag
if (-not $ImageTag) {
    $ImageTag = "latest"
}

# AWS Account and ECR base
$awsRegion = "us-east-1"
$awsAccountId = "219024422597"
$ecrBase = "$awsAccountId.dkr.ecr.$awsRegion.amazonaws.com"

# Cluster name follows pattern: <env>-ih-agents
$clusterName = "$Environment-ih-agents"

# Image mapping: agent type -> ECR repository
$imageMapping = @{
    "deployer" = "reinvention-ai/ih-agents-code-deployer"
    "builder"  = "reinvention-ai/ih-agents-ecs-codebuilder"
    # All others use multi-agent
}
$defaultImage = "reinvention-ai/ih-agents-multi-agent"

# Agent types to update
$agentTypes = @(
    "developer"
    "ui-developer"
    "ux-expert"
    "builder"
    "architect"
    "business-analyst"
    "scrum-master"
    "deployer"
    "tester"
)

# =============================================================================
# Helper Functions
# =============================================================================

function Get-EcrImage {
    param(
        [string]$AgentType,
        [string]$Tag
    )
    
    $repository = if ($imageMapping.ContainsKey($AgentType)) {
        $imageMapping[$AgentType]
    } else {
        $defaultImage
    }
    
    return "$ecrBase/${repository}:$Tag"
}

function Write-Step {
    param([string]$Message)
    Write-Host "`n>>> $Message" -ForegroundColor Cyan
}

function Write-Success {
    param([string]$Message)
    Write-Host "    [OK] $Message" -ForegroundColor Green
}

function Write-Info {
    param([string]$Message)
    Write-Host "    $Message" -ForegroundColor Gray
}

function Write-DryRun {
    param([string]$Message)
    Write-Host "    [DRY-RUN] $Message" -ForegroundColor Yellow
}

# =============================================================================
# Main Script
# =============================================================================

Write-Host "=============================================" -ForegroundColor Green
Write-Host "ECS Task Definition Image Updater" -ForegroundColor Green
Write-Host "=============================================" -ForegroundColor Green
Write-Host ""
Write-Host "Environment: $Environment"
Write-Host "Cluster:     $clusterName"
Write-Host "Image Tag:   $ImageTag"
Write-Host "ECR Base:    $ecrBase"
if ($DryRun) {
    Write-Host "Mode:        DRY-RUN (no changes will be made)" -ForegroundColor Yellow
}
Write-Host ""

# Verify cluster exists
Write-Step "Verifying cluster exists..."
$clusterCheck = cmd /c "aws ecs describe-clusters --clusters $clusterName --query clusters[?status=='ACTIVE'].clusterName --output text 2>&1"
if ($clusterCheck -is [array]) { $clusterCheck = $clusterCheck[0] }
$clusterCheck = $clusterCheck.Trim()
if ($LASTEXITCODE -ne 0 -or $clusterCheck -ne $clusterName) {
    Write-Error "Cluster $clusterName not found or not active. Ensure you're connected to the correct AWS account."
    exit 1
}
Write-Success "Cluster $clusterName exists and is active"

# Process each agent type
$updatedServices = @()
$failedServices = @()

foreach ($agentType in $agentTypes) {
    $taskFamily = "$Environment-ih-agent-$agentType"
    $serviceName = "$Environment-ih-agent-$agentType-service"
    $newImage = Get-EcrImage -AgentType $agentType -Tag $ImageTag
    
    Write-Step "Processing: $agentType"
    Write-Info "Task Family:  $taskFamily"
    Write-Info "Service:      $serviceName"
    Write-Info "New Image:    $newImage"
    
    try {
        # Get current task definition
        Write-Info "Fetching current task definition..."
        $taskDefJson = cmd /c "aws ecs describe-task-definition --task-definition $taskFamily --output json 2>&1"
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "Could not find task definition $taskFamily. Skipping."
            $failedServices += $agentType
            continue
        }
        
        # Join array output to string if needed
        if ($taskDefJson -is [array]) {
            $taskDefJson = $taskDefJson -join "`n"
        }
        
        $taskDef = $taskDefJson | ConvertFrom-Json
        $currentImage = $taskDef.taskDefinition.containerDefinitions[0].image
        Write-Info "Current Image: $currentImage"
        
        if ($currentImage -eq $newImage) {
            Write-Info "Image already up to date. Skipping."
            continue
        }
        
        if ($DryRun) {
            Write-DryRun "Would update image from:"
            Write-DryRun "  $currentImage"
            Write-DryRun "To:"
            Write-DryRun "  $newImage"
            Write-DryRun "Would register new task definition and update service"
            $updatedServices += $agentType
            continue
        }
        
        # Create new task definition with updated image
        # Only include fields that are present and non-null
        $newTaskDef = @{
            family = $taskDef.taskDefinition.family
            taskRoleArn = $taskDef.taskDefinition.taskRoleArn
            executionRoleArn = $taskDef.taskDefinition.executionRoleArn
            networkMode = $taskDef.taskDefinition.networkMode
            containerDefinitions = $taskDef.taskDefinition.containerDefinitions
            requiresCompatibilities = $taskDef.taskDefinition.requiresCompatibilities
            cpu = $taskDef.taskDefinition.cpu
            memory = $taskDef.taskDefinition.memory
        }
        
        # Add optional fields only if they exist
        if ($taskDef.taskDefinition.runtimePlatform) {
            $newTaskDef.runtimePlatform = $taskDef.taskDefinition.runtimePlatform
        }
        
        # Update the image
        $newTaskDef.containerDefinitions[0].image = $newImage
        
        # Write to temp file and register (use WriteAllText to avoid BOM)
        $tempFile = [System.IO.Path]::GetTempFileName() + ".json"
        $jsonContent = $newTaskDef | ConvertTo-Json -Depth 20 -Compress
        [System.IO.File]::WriteAllText($tempFile, $jsonContent)
        
        Write-Info "Registering new task definition revision..."
        $registerResult = cmd /c "aws ecs register-task-definition --cli-input-json file://$tempFile --output json 2>&1"
        Remove-Item $tempFile -Force
        
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "Failed to register task definition: $registerResult"
            $failedServices += $agentType
            continue
        }
        
        # Join array output to string if needed
        if ($registerResult -is [array]) {
            $registerResult = $registerResult -join "`n"
        }
        
        $newTaskDefArn = ($registerResult | ConvertFrom-Json).taskDefinition.taskDefinitionArn
        Write-Success "Registered: $newTaskDefArn"
        
        # Update the service
        Write-Info "Updating service to use new task definition..."
        $updateResult = cmd /c "aws ecs update-service --cluster $clusterName --service $serviceName --task-definition $newTaskDefArn --force-new-deployment --output json 2>&1"
        
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "Failed to update service: $updateResult"
            $failedServices += $agentType
            continue
        }
        
        Write-Success "Service updated and deployment triggered"
        $updatedServices += $agentType
        
    } catch {
        Write-Warning "Error processing $agentType : $_"
        $failedServices += $agentType
    }
}

# =============================================================================
# Summary
# =============================================================================
Write-Host "`n=============================================" -ForegroundColor Green
Write-Host "Update Complete!" -ForegroundColor Green
Write-Host "=============================================" -ForegroundColor Green

if ($DryRun) {
    Write-Host "`n[DRY-RUN] No changes were made." -ForegroundColor Yellow
}

Write-Host "`nServices Updated: $($updatedServices.Count)"
if ($updatedServices.Count -gt 0) {
    $updatedServices | ForEach-Object { Write-Host "  - $_" -ForegroundColor Green }
}

if ($failedServices.Count -gt 0) {
    Write-Host "`nServices Failed: $($failedServices.Count)" -ForegroundColor Red
    $failedServices | ForEach-Object { Write-Host "  - $_" -ForegroundColor Red }
}

Write-Host "`nImage Assignments:" -ForegroundColor Cyan
foreach ($agentType in $agentTypes) {
    $image = Get-EcrImage -AgentType $agentType -Tag $ImageTag
    Write-Host "  $agentType -> $image"
}

if (-not $DryRun -and $updatedServices.Count -gt 0) {
    Write-Host "`nNext Steps:" -ForegroundColor Yellow
    Write-Host "  1. Monitor deployments:"
    Write-Host "     aws ecs describe-services --cluster $clusterName --services $($updatedServices | ForEach-Object { '$Environment-ih-agent-$_-service' })"
    Write-Host ""
    Write-Host "  2. Check service events:"
    Write-Host "     aws ecs describe-services --cluster $clusterName --services <service-name> --query 'services[0].events[:5]'"
}
