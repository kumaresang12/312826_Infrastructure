<#
.SYNOPSIS
    Checks the status of demo02-ih-agents ECS cluster and all related resources.

.DESCRIPTION
    This script provides a comprehensive status check of:
    - ECS cluster status
    - All ECS services (running count, desired count, status)
    - Target group health
    - ALB information
    - Recent deployment events

.PARAMETER ConfigPath
    Path to the config.ps1 configuration file. Defaults to .\config.ps1

.EXAMPLE
    .\status.ps1
    Shows full status of all resources.

.NOTES
    Author: Generated for eloy.domingo
    Date: 2026-04-29
    Requires: AWS CLI v2, PowerShell 7+
#>

[CmdletBinding()]
param(
    [string]$ConfigPath = ".\config.ps1"
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

# =============================================================================
# Load Configuration
# =============================================================================
. "$ConfigPath"

$prefix = $Config.RESOURCE_PREFIX
$clusterName = $Config.CLUSTER_NAME
$albName = "${prefix}-ih-agents-alb"

Write-Host "`n========================================" -ForegroundColor Cyan
Write-Host "demo02-ih-agents Status Check" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan

# =============================================================================
# ECS Cluster Status
# =============================================================================
Write-Host "`n--- ECS Cluster ---" -ForegroundColor Green
$clusterInfo = aws ecs describe-clusters --clusters $clusterName --include SETTINGS --output json 2>$null | ConvertFrom-Json

if ($clusterInfo.clusters.Count -gt 0) {
    $cluster = $clusterInfo.clusters[0]
    Write-Host "Cluster Name: $($cluster.clusterName)"
    Write-Host "Status: $($cluster.status)"
    Write-Host "Active Services: $($cluster.activeServicesCount)"
    Write-Host "Running Tasks: $($cluster.runningTasksCount)"
    Write-Host "Pending Tasks: $($cluster.pendingTasksCount)"
    Write-Host "Container Insights: $($cluster.settings | Where-Object { $_.name -eq 'containerInsights' } | Select-Object -ExpandProperty value)"
} else {
    Write-Host "Cluster not found!" -ForegroundColor Red
}

# =============================================================================
# ALB Status
# =============================================================================
Write-Host "`n--- Application Load Balancer ---" -ForegroundColor Green
$albInfo = aws elbv2 describe-load-balancers --names $albName --output json 2>$null | ConvertFrom-Json

if ($albInfo.LoadBalancers.Count -gt 0) {
    $alb = $albInfo.LoadBalancers[0]
    Write-Host "ALB Name: $($alb.LoadBalancerName)"
    Write-Host "DNS Name: $($alb.DNSName)"
    Write-Host "State: $($alb.State.Code)"
    Write-Host "Scheme: $($alb.Scheme)"
    Write-Host "Type: $($alb.Type)"
} else {
    Write-Host "ALB not found!" -ForegroundColor Red
}

# =============================================================================
# Services Status
# =============================================================================
Write-Host "`n--- ECS Services ---" -ForegroundColor Green
Write-Host ("{0,-35} {1,-10} {2,-10} {3,-10} {4,-15}" -f "Service", "Desired", "Running", "Pending", "Status")
Write-Host ("{0,-35} {1,-10} {2,-10} {3,-10} {4,-15}" -f "-------", "-------", "-------", "-------", "------")

foreach ($agent in $AgentTypes) {
    $serviceName = "${prefix}-ih-agent-$($agent.Name)-service"
    $serviceInfo = aws ecs describe-services --cluster $clusterName --services $serviceName --output json 2>$null | ConvertFrom-Json
    
    if ($serviceInfo.services.Count -gt 0) {
        $service = $serviceInfo.services[0]
        $statusColor = switch ($service.status) {
            "ACTIVE" { if ($service.runningCount -eq $service.desiredCount) { "Green" } else { "Yellow" } }
            default { "Red" }
        }
        Write-Host ("{0,-35} {1,-10} {2,-10} {3,-10} {4,-15}" -f `
            $service.serviceName, `
            $service.desiredCount, `
            $service.runningCount, `
            $service.pendingCount, `
            $service.status) -ForegroundColor $statusColor
    } else {
        Write-Host ("{0,-35} {1,-10}" -f $serviceName, "NOT FOUND") -ForegroundColor Red
    }
}

# =============================================================================
# Target Group Health
# =============================================================================
Write-Host "`n--- Target Group Health ---" -ForegroundColor Green
Write-Host ("{0,-30} {1,-10} {2,-10} {3,-10}" -f "Target Group", "Healthy", "Unhealthy", "Draining")
Write-Host ("{0,-30} {1,-10} {2,-10} {3,-10}" -f "------------", "-------", "---------", "--------")

foreach ($agent in $AgentTypes) {
    $agentSlug = $agent.Name -replace "-", ""
    $tgName = "${prefix}-ih-$agentSlug"
    if ($tgName.Length -gt 32) {
        $tgName = $tgName.Substring(0, 32)
    }
    
    $tgArn = aws elbv2 describe-target-groups --names $tgName --query "TargetGroups[0].TargetGroupArn" --output text 2>$null
    
    if ($tgArn -and $tgArn -ne "None") {
        $healthInfo = aws elbv2 describe-target-health --target-group-arn $tgArn --output json 2>$null | ConvertFrom-Json
        
        $healthy = ($healthInfo.TargetHealthDescriptions | Where-Object { $_.TargetHealth.State -eq "healthy" }).Count
        $unhealthy = ($healthInfo.TargetHealthDescriptions | Where-Object { $_.TargetHealth.State -eq "unhealthy" }).Count
        $draining = ($healthInfo.TargetHealthDescriptions | Where-Object { $_.TargetHealth.State -eq "draining" }).Count
        
        $healthColor = if ($unhealthy -gt 0) { "Red" } elseif ($healthy -gt 0) { "Green" } else { "Yellow" }
        Write-Host ("{0,-30} {1,-10} {2,-10} {3,-10}" -f $tgName, $healthy, $unhealthy, $draining) -ForegroundColor $healthColor
    } else {
        Write-Host ("{0,-30} {1,-10}" -f $tgName, "NOT FOUND") -ForegroundColor Red
    }
}

# =============================================================================
# Recent Events (last 3 per service)
# =============================================================================
Write-Host "`n--- Recent Service Events ---" -ForegroundColor Green

foreach ($agent in $AgentTypes) {
    $serviceName = "${prefix}-ih-agent-$($agent.Name)-service"
    $serviceInfo = aws ecs describe-services --cluster $clusterName --services $serviceName --output json 2>$null | ConvertFrom-Json
    
    if ($serviceInfo.services.Count -gt 0) {
        $events = $serviceInfo.services[0].events | Select-Object -First 2
        if ($events.Count -gt 0) {
            Write-Host "`n$serviceName:" -ForegroundColor Magenta
            foreach ($event in $events) {
                $timestamp = [DateTime]::Parse($event.createdAt).ToString("yyyy-MM-dd HH:mm:ss")
                Write-Host "  [$timestamp] $($event.message)"
            }
        }
    }
}

# =============================================================================
# Endpoints
# =============================================================================
if ($albInfo.LoadBalancers.Count -gt 0) {
    $albDns = $albInfo.LoadBalancers[0].DNSName
    Write-Host "`n--- Agent Endpoints ---" -ForegroundColor Green
    foreach ($agent in $AgentTypes) {
        Write-Host "  http://$albDns/riai/agent/$($agent.Name)/"
    }
}

Write-Host "`n========================================" -ForegroundColor Cyan
Write-Host "Status check complete" -ForegroundColor Cyan
Write-Host "========================================`n" -ForegroundColor Cyan
