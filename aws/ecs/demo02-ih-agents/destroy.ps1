<#
.SYNOPSIS
    Destroys all ih-agents ECS cluster resources.

.DESCRIPTION
    This script removes all AWS resources created by the deploy.ps1 script:
    - ECS services (scaled to 0 first, then deleted)
    - Task definitions (deregistered)
    - ECS cluster
    - ALB resources (listeners, rules, target groups, load balancer)
    - Security groups
    - IAM roles and policies
    - CloudWatch log groups

.PARAMETER ConfigPath
    Path to the config.ps1 configuration file. Defaults to .\config.ps1

.PARAMETER DryRun
    If specified, only prints commands without executing them.

.PARAMETER Force
    If specified, skips confirmation prompts.

.EXAMPLE
    .\destroy.ps1
    Destroys all resources with confirmation prompts.

.EXAMPLE
    .\destroy.ps1 -DryRun
    Shows what would be deleted without actually deleting.

.EXAMPLE
    .\destroy.ps1 -Force
    Destroys all resources without confirmation.

.NOTES
    Author: Generated for eloy.domingo
    Date: 2026-04-29
    Requires: AWS CLI v2, PowerShell 7+
#>

[CmdletBinding()]
param(
    [string]$ConfigPath = ".\config.ps1",
    [switch]$DryRun,
    [switch]$Force
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

# =============================================================================
# Load Configuration
# =============================================================================
Write-Host "Loading configuration from $ConfigPath..." -ForegroundColor Cyan
. "$ConfigPath"

# Resource naming
$prefix = $Config.RESOURCE_PREFIX
$clusterName = $Config.CLUSTER_NAME
$taskRoleName = "${prefix}-ih-agents-task-role"
$executionRoleName = "${prefix}-ih-agents-execution-role"
$taskPolicyName = "${prefix}-ih-agents-task-policy"
$taskPolicyArn = "arn:aws:iam::$($Config.AWS_ACCOUNT_ID):policy/$taskPolicyName"
$albName = "${prefix}-ih-agents-alb"
$albSgName = "${prefix}-riai-ecs-alb-sg"
$ecsSgName = "${prefix}-riai-ecs-agent-sg"

# =============================================================================
# Confirmation
# =============================================================================
if (-not $Force -and -not $DryRun) {
    Write-Host "`n!!! WARNING !!!" -ForegroundColor Red
    Write-Host "This will permanently delete all ih-agents resources:" -ForegroundColor Red
    Write-Host "  - ECS Cluster: $clusterName"
    Write-Host "  - All $($AgentTypes.Count) services and task definitions"
    Write-Host "  - ALB: $albName"
    Write-Host "  - Security groups: $albSgName, $ecsSgName"
    Write-Host "  - IAM roles: $taskRoleName, $executionRoleName"
    Write-Host "  - CloudWatch log groups"
    Write-Host ""
    $confirm = Read-Host "Type 'DELETE' to confirm"
    if ($confirm -ne "DELETE") {
        Write-Host "Aborted." -ForegroundColor Yellow
        exit 0
    }
}

# =============================================================================
# Helper Functions
# =============================================================================
function Invoke-AwsCli {
    param([string]$Command)
    
    if ($DryRun) {
        Write-Host "[DRY-RUN] aws $Command" -ForegroundColor Yellow
        return $null
    }
    
    Write-Verbose "Executing: aws $Command"
    $result = Invoke-Expression "aws $Command" 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Verbose "Command returned non-zero: $result"
    }
    return $result
}

# =============================================================================
# Step 1: Delete ECS Services
# =============================================================================
Write-Host "`n=== Step 1: Deleting ECS Services ===" -ForegroundColor Red

foreach ($agent in $AgentTypes) {
    $agentType = $agent.Name
    $serviceName = "${prefix}-ih-agent-$agentType-service"
    
    Write-Host "Deleting service: $serviceName..."
    
    # Scale to 0
    Invoke-AwsCli "ecs update-service --cluster $clusterName --service $serviceName --desired-count 0" 2>$null | Out-Null
    
    # Delete service
    Invoke-AwsCli "ecs delete-service --cluster $clusterName --service $serviceName --force" 2>$null | Out-Null
    Write-Host "  Deleted" -ForegroundColor Cyan
}

# Wait for services to drain
if (-not $DryRun) {
    Write-Host "Waiting 30 seconds for services to drain..."
    Start-Sleep -Seconds 30
}

# =============================================================================
# Step 2: Deregister Task Definitions
# =============================================================================
Write-Host "`n=== Step 2: Deregistering Task Definitions ===" -ForegroundColor Red

foreach ($agent in $AgentTypes) {
    $agentType = $agent.Name
    $taskFamily = "${prefix}-ih-agent-$agentType"
    
    Write-Host "Deregistering task definitions for family: $taskFamily..."
    
    # Get all revisions
    $taskDefs = aws ecs list-task-definitions --family-prefix $taskFamily --output text 2>$null
    if ($taskDefs) {
        foreach ($taskDefArn in ($taskDefs -split '\s+' | Where-Object { $_ -match "task-definition" })) {
            Invoke-AwsCli "ecs deregister-task-definition --task-definition $taskDefArn" | Out-Null
        }
        Write-Host "  Deregistered" -ForegroundColor Cyan
    }
}

# =============================================================================
# Step 3: Delete ECS Cluster
# =============================================================================
Write-Host "`n=== Step 3: Deleting ECS Cluster ===" -ForegroundColor Red

Write-Host "Deleting cluster: $clusterName..."
Invoke-AwsCli "ecs delete-cluster --cluster $clusterName" | Out-Null
Write-Host "  Deleted" -ForegroundColor Cyan

# =============================================================================
# Step 4: Delete ALB Resources
# =============================================================================
Write-Host "`n=== Step 4: Deleting ALB Resources ===" -ForegroundColor Red

# Get ALB ARN
$albArn = aws elbv2 describe-load-balancers --names $albName --query "LoadBalancers[0].LoadBalancerArn" --output text 2>$null

if ($albArn -and $albArn -ne "None") {
    # Get and delete listeners
    Write-Host "Deleting listeners..."
    $listeners = aws elbv2 describe-listeners --load-balancer-arn $albArn --query "Listeners[].ListenerArn" --output text 2>$null
    if ($listeners) {
        foreach ($listenerArn in ($listeners -split '\s+' | Where-Object { $_ })) {
            Invoke-AwsCli "elbv2 delete-listener --listener-arn $listenerArn" | Out-Null
        }
        Write-Host "  Deleted listeners" -ForegroundColor Cyan
    }
    
    # Delete ALB
    Write-Host "Deleting ALB: $albName..."
    Invoke-AwsCli "elbv2 delete-load-balancer --load-balancer-arn $albArn" | Out-Null
    Write-Host "  Deleted ALB" -ForegroundColor Cyan
    
    # Wait for ALB to be fully deleted
    if (-not $DryRun) {
        Write-Host "Waiting 30 seconds for ALB to be deleted..."
        Start-Sleep -Seconds 30
    }
}

# Delete Target Groups
Write-Host "Deleting target groups..."
foreach ($agent in $AgentTypes) {
    $agentSlug = $agent.Name -replace "-", ""
    $tgName = "${prefix}-ih-$agentSlug"
    if ($tgName.Length -gt 32) {
        $tgName = $tgName.Substring(0, 32)
    }
    
    $tgArn = aws elbv2 describe-target-groups --names $tgName --query "TargetGroups[0].TargetGroupArn" --output text 2>$null
    if ($tgArn -and $tgArn -ne "None") {
        Invoke-AwsCli "elbv2 delete-target-group --target-group-arn $tgArn" | Out-Null
        Write-Host "  Deleted target group: $tgName" -ForegroundColor Cyan
    }
}

# =============================================================================
# Step 5: Delete Security Groups
# =============================================================================
Write-Host "`n=== Step 5: Deleting Security Groups ===" -ForegroundColor Red

# Wait for Fargate ENIs to fully release before deleting security groups
if (-not $DryRun) {
    Write-Host "Waiting 60 seconds for Fargate ENIs to release..."
    Start-Sleep -Seconds 60
}

# Delete ECS SG first (it references ALB SG)
Write-Host "Deleting ECS security group: $ecsSgName..."
$ecsSgId = aws ec2 describe-security-groups --filters "Name=group-name,Values=$ecsSgName" --query "SecurityGroups[0].GroupId" --output text 2>$null
if ($ecsSgId -and $ecsSgId -ne "None") {
    Invoke-AwsCli "ec2 delete-security-group --group-id $ecsSgId" | Out-Null
    Write-Host "  Deleted" -ForegroundColor Cyan
}

# Delete ALB SG
Write-Host "Deleting ALB security group: $albSgName..."
$albSgId = aws ec2 describe-security-groups --filters "Name=group-name,Values=$albSgName" --query "SecurityGroups[0].GroupId" --output text 2>$null
if ($albSgId -and $albSgId -ne "None") {
    Invoke-AwsCli "ec2 delete-security-group --group-id $albSgId" | Out-Null
    Write-Host "  Deleted" -ForegroundColor Cyan
}

# =============================================================================
# Step 6: Delete IAM Roles and Policies
# =============================================================================
Write-Host "`n=== Step 6: Deleting IAM Roles and Policies ===" -ForegroundColor Red

# Detach and delete task role
Write-Host "Deleting task role: $taskRoleName..."
Invoke-AwsCli "iam detach-role-policy --role-name $taskRoleName --policy-arn $taskPolicyArn" 2>$null | Out-Null
Invoke-AwsCli "iam delete-role --role-name $taskRoleName" 2>$null | Out-Null
Write-Host "  Deleted" -ForegroundColor Cyan

# Detach and delete execution role  
Write-Host "Deleting execution role: $executionRoleName..."
Invoke-AwsCli "iam detach-role-policy --role-name $executionRoleName --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy" 2>$null | Out-Null
Invoke-AwsCli "iam delete-role --role-name $executionRoleName" 2>$null | Out-Null
Write-Host "  Deleted" -ForegroundColor Cyan

# Delete task policy
Write-Host "Deleting task policy: $taskPolicyName..."
Invoke-AwsCli "iam delete-policy --policy-arn $taskPolicyArn" 2>$null | Out-Null
Write-Host "  Deleted" -ForegroundColor Cyan

# =============================================================================
# Step 7: Delete CloudWatch Log Groups
# =============================================================================
Write-Host "`n=== Step 7: Deleting CloudWatch Log Groups ===" -ForegroundColor Red

foreach ($agent in $AgentTypes) {
    $logGroup = "/ecs/$clusterName/$($agent.Name)"
    Write-Host "Deleting log group: $logGroup..."
    Invoke-AwsCli "logs delete-log-group --log-group-name $logGroup" 2>$null | Out-Null
    Write-Host "  Deleted" -ForegroundColor Cyan
}

# =============================================================================
# Summary
# =============================================================================
Write-Host "`n=============================================" -ForegroundColor Green
Write-Host "Cleanup Complete!" -ForegroundColor Green
Write-Host "=============================================" -ForegroundColor Green
Write-Host "`nAll ih-agents resources have been deleted."
