<#
.SYNOPSIS
    Deploys the dev01-ih-agents ECS cluster with all services, ALB, IAM roles, etc.

.DESCRIPTION
    This script creates all AWS resources needed to run the ih-agents ECS cluster:
    - IAM roles and policies
    - Security groups
    - Application Load Balancer with target groups and listener rules
    - ECS cluster with Fargate capacity provider
    - CloudWatch log groups
    - Task definitions for each agent type
    - ECS services connected to the ALB

.PARAMETER ConfigPath
    Path to the config.ps1 configuration file. Defaults to .\config.ps1

.PARAMETER DryRun
    If specified, only prints commands without executing them.

.EXAMPLE
    .\deploy.ps1
    Deploys using the default config.ps1 file.

.EXAMPLE
    .\deploy.ps1 -DryRun
    Shows what would be created without actually creating resources.

.NOTES
    Author: Generated for eloy.domingo
    Date: 2026-04-29
    Requires: AWS CLI v2, PowerShell 7+
#>

[CmdletBinding()]
param(
    [string]$ConfigPath = ".\config.ps1",
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

# =============================================================================
# Load Configuration
# =============================================================================
Write-Host "Loading configuration from $ConfigPath..." -ForegroundColor Cyan
. "$ConfigPath"

# Validate required placeholders are updated
$requiredParams = @("AWS_ACCOUNT_ID", "VPC_ID", "VPC_CIDR", "PRIVATE_SUBNET_1", "PRIVATE_SUBNET_2", 
                     "PUBLIC_SUBNET_1", "PUBLIC_SUBNET_2", "ECR_IMAGE")
foreach ($param in $requiredParams) {
    if ($Config[$param] -like "PLACEHOLDER*") {
        Write-Error "Configuration error: $param is still a placeholder. Update config.ps1 before running."
        exit 1
    }
}

# Resource naming
$prefix = $Config.RESOURCE_PREFIX
$clusterName = $Config.CLUSTER_NAME
$taskRoleName = "${prefix}-ih-agents-task-role"
$executionRoleName = "${prefix}-ih-agents-execution-role"
$albName = "${prefix}-ih-agents-alb"
$albSgName = "${prefix}-riai-ecs-alb-sg"
$ecsSgName = "${prefix}-riai-ecs-agent-sg"

# Tags as CLI format (Key=x,Value=y format works with most AWS CLI commands)
$tags = "Key=Owner,Value=$($Config.OWNER_TAG) Key=Environment,Value=$($Config.ENVIRONMENT_TAG) Key=Project,Value=$($Config.PROJECT_TAG) Key=airid,Value=$($Config.AIRID_TAG)"

# =============================================================================
# Helper Functions
# =============================================================================
function Invoke-AwsCli {
    param(
        [string]$Command,
        [switch]$SuppressErrors
    )
    
    if ($DryRun) {
        Write-Host "[DRY-RUN] aws $Command" -ForegroundColor Yellow
        return $null
    }
    
    Write-Verbose "Executing: aws $Command"
    # Use cmd /c to avoid PowerShell parsing issues with JSON
    $result = cmd /c "aws $Command 2>&1"
    if ($LASTEXITCODE -ne 0) {
        if (-not $SuppressErrors) {
            Write-Warning "Command failed: aws $Command"
            Write-Warning "Error: $result"
        }
        return $null
    }
    return $result
}

function Get-TagSpecification {
    param(
        [string]$ResourceType,
        [hashtable]$ExtraTags = @{}
    )
    
    $allTags = @(
        @{Key="Owner"; Value=$Config.OWNER_TAG}
        @{Key="Environment"; Value=$Config.ENVIRONMENT_TAG}
        @{Key="Project"; Value=$Config.PROJECT_TAG}
        @{Key="airid"; Value=$Config.AIRID_TAG}
    )
    foreach ($key in $ExtraTags.Keys) {
        $allTags += @{Key=$key; Value=$ExtraTags[$key]}
    }
    
    $tagsArray = ($allTags | ForEach-Object { "{Key=$($_.Key),Value=$($_.Value)}" }) -join ","
    return "ResourceType=$ResourceType,Tags=[$tagsArray]"
}

function Replace-Placeholders {
    param(
        [string]$TemplateContent,
        [hashtable]$Replacements
    )
    
    $content = $TemplateContent
    foreach ($key in $Replacements.Keys) {
        # Use simple string replace instead of regex to avoid escaping issues
        $content = $content.Replace("`${$key}", $Replacements[$key])
    }
    return $content
}

function Test-ResourceExists {
    param(
        [string]$ResourceType,
        [string]$ResourceName
    )
    
    $ErrorActionPreference = "SilentlyContinue"
    
    switch ($ResourceType) {
        "role" {
            $null = aws iam get-role --role-name $ResourceName 2>&1
            return $LASTEXITCODE -eq 0
        }
        "policy" {
            $null = aws iam get-policy --policy-arn $ResourceName 2>&1
            return $LASTEXITCODE -eq 0
        }
        "cluster" {
            $result = aws ecs describe-clusters --clusters $ResourceName --query "clusters[?status=='ACTIVE'].clusterName" --output text 2>&1
            return ($LASTEXITCODE -eq 0) -and ($result -eq $ResourceName)
        }
        "security-group" {
            $result = aws ec2 describe-security-groups --filters "Name=group-name,Values=$ResourceName" --query "SecurityGroups[0].GroupId" --output text 2>&1
            return ($LASTEXITCODE -eq 0) -and $result -and ($result -ne "None")
        }
        "alb" {
            $null = aws elbv2 describe-load-balancers --names $ResourceName 2>&1
            return $LASTEXITCODE -eq 0
        }
        default {
            return $false
        }
    }
}

# =============================================================================
# Step 1: Create IAM Roles and Policies
# =============================================================================
Write-Host "`n=== Step 1: Creating IAM Roles and Policies ===" -ForegroundColor Green

# Create execution role
Write-Host "Creating execution role: $executionRoleName..."
if (Test-ResourceExists -ResourceType "role" -ResourceName $executionRoleName) {
    Write-Host "  Execution role already exists, skipping." -ForegroundColor Yellow
} else {
    $trustPolicyPath = Join-Path $ScriptDir "policies\ecs-task-trust-policy.json"
    Invoke-AwsCli "iam create-role --role-name $executionRoleName --assume-role-policy-document file://$trustPolicyPath --description dev01-ih-agents-execution-role --tags $tags" | Out-Null
    
    # Attach managed policy
    Invoke-AwsCli "iam attach-role-policy --role-name $executionRoleName --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy" | Out-Null
    Write-Host "  Created execution role and attached AmazonECSTaskExecutionRolePolicy" -ForegroundColor Cyan
}

# Create task role
Write-Host "Creating task role: $taskRoleName..."
if (Test-ResourceExists -ResourceType "role" -ResourceName $taskRoleName) {
    Write-Host "  Task role already exists, skipping." -ForegroundColor Yellow
} else {
    $trustPolicyPath = Join-Path $ScriptDir "policies\ecs-task-trust-policy.json"
    Invoke-AwsCli "iam create-role --role-name $taskRoleName --assume-role-policy-document file://$trustPolicyPath --description dev01-ih-agents-task-role-bedrock-lambda --tags $tags" | Out-Null
    Write-Host "  Created task role" -ForegroundColor Cyan
}

# Create and attach task role policy
$taskPolicyName = "${prefix}-ih-agents-task-policy"
$taskPolicyArn = "arn:aws:iam::$($Config.AWS_ACCOUNT_ID):policy/$taskPolicyName"

Write-Host "Creating task role policy: $taskPolicyName..."
if (Test-ResourceExists -ResourceType "policy" -ResourceName $taskPolicyArn) {
    Write-Host "  Task policy already exists, skipping." -ForegroundColor Yellow
} else {
    # Generate policy from template
    $templatePath = Join-Path $ScriptDir "policies\task-role-policy.template.json"
    $templateContent = Get-Content $templatePath -Raw
    $policyContent = Replace-Placeholders -TemplateContent $templateContent -Replacements @{
        "AWS_ACCOUNT_ID" = $Config.AWS_ACCOUNT_ID
        "ARTIFACT_BUCKET" = $Config.ARTIFACT_BUCKET
    }
    
    $tempPolicyFile = [System.IO.Path]::GetTempFileName() + ".json"
    # Use WriteAllText to avoid UTF-8 BOM which AWS CLI can't parse
    [System.IO.File]::WriteAllText($tempPolicyFile, $policyContent)
    
    Invoke-AwsCli "iam create-policy --policy-name $taskPolicyName --policy-document file://$tempPolicyFile --description dev01-ih-agents-bedrock-lambda-s3-cloudwatch --tags $tags" | Out-Null
    Remove-Item $tempPolicyFile -Force
    Write-Host "  Created task policy" -ForegroundColor Cyan
}

# Attach policy to task role
Write-Host "Attaching policy to task role..."
Invoke-AwsCli "iam attach-role-policy --role-name $taskRoleName --policy-arn $taskPolicyArn" -SuppressErrors | Out-Null

# =============================================================================
# Step 2: Create Security Groups
# =============================================================================
Write-Host "`n=== Step 2: Creating Security Groups ===" -ForegroundColor Green

# ALB Security Group
Write-Host "Creating ALB security group: $albSgName..."
$albSgId = $null
if (Test-ResourceExists -ResourceType "security-group" -ResourceName $albSgName) {
    $albSgId = aws ec2 describe-security-groups --filters "Name=group-name,Values=$albSgName" --query "SecurityGroups[0].GroupId" --output text
    Write-Host "  ALB security group already exists: $albSgId" -ForegroundColor Yellow
} else {
    $sgTagSpec = Get-TagSpecification -ResourceType "security-group"
    $result = Invoke-AwsCli "ec2 create-security-group --group-name $albSgName --description dev01-ih-agents-alb-sg --vpc-id $($Config.VPC_ID) --tag-specifications $sgTagSpec --output json"
    if ($result) {
        $sgResult = $result | ConvertFrom-Json
        $albSgId = $sgResult.GroupId
        
        # Add inbound rules for HTTP/HTTPS
        Invoke-AwsCli "ec2 authorize-security-group-ingress --group-id $albSgId --protocol tcp --port 80 --cidr 0.0.0.0/0" | Out-Null
        Invoke-AwsCli "ec2 authorize-security-group-ingress --group-id $albSgId --protocol tcp --port 443 --cidr 0.0.0.0/0" | Out-Null
        Write-Host "  Created ALB security group: $albSgId" -ForegroundColor Cyan
    }
}

# ECS Security Group
Write-Host "Creating ECS security group: $ecsSgName..."
$ecsSgId = $null
if (Test-ResourceExists -ResourceType "security-group" -ResourceName $ecsSgName) {
    $ecsSgId = aws ec2 describe-security-groups --filters "Name=group-name,Values=$ecsSgName" --query "SecurityGroups[0].GroupId" --output text
    Write-Host "  ECS security group already exists: $ecsSgId" -ForegroundColor Yellow
} else {
    $sgTagSpec = Get-TagSpecification -ResourceType "security-group"
    $result = Invoke-AwsCli "ec2 create-security-group --group-name $ecsSgName --description dev01-ih-agents-ecs-tasks-sg --vpc-id $($Config.VPC_ID) --tag-specifications $sgTagSpec --output json"
    if ($result) {
        $sgResult = $result | ConvertFrom-Json
        $ecsSgId = $sgResult.GroupId
        
        # Allow inbound from VPC CIDR on port 8000
        Invoke-AwsCli "ec2 authorize-security-group-ingress --group-id $ecsSgId --protocol tcp --port 8000 --cidr $($Config.VPC_CIDR)" | Out-Null
        
        # Allow outbound HTTP/HTTPS 
        Invoke-AwsCli "ec2 revoke-security-group-egress --group-id $ecsSgId --protocol all --cidr 0.0.0.0/0" -SuppressErrors | Out-Null
        Invoke-AwsCli "ec2 authorize-security-group-egress --group-id $ecsSgId --protocol tcp --port 80 --cidr 0.0.0.0/0" | Out-Null
        Invoke-AwsCli "ec2 authorize-security-group-egress --group-id $ecsSgId --protocol tcp --port 443 --cidr 0.0.0.0/0" | Out-Null
        
        Write-Host "  Created ECS security group: $ecsSgId" -ForegroundColor Cyan
    }
}

# Add egress rule to ALB SG for ECS traffic
Write-Host "Configuring ALB egress to ECS..."
if ($albSgId -and $Config.VPC_CIDR) {
    Invoke-AwsCli "ec2 authorize-security-group-egress --group-id $albSgId --protocol tcp --port 8000 --cidr $($Config.VPC_CIDR)" -SuppressErrors | Out-Null
}

# =============================================================================
# Step 3: Create Application Load Balancer
# =============================================================================
Write-Host "`n=== Step 3: Creating Application Load Balancer ===" -ForegroundColor Green

$albArn = $null
Write-Host "Creating ALB: $albName..."
if (Test-ResourceExists -ResourceType "alb" -ResourceName $albName) {
    $albArn = aws elbv2 describe-load-balancers --names $albName --query "LoadBalancers[0].LoadBalancerArn" --output text
    Write-Host "  ALB already exists: $albArn" -ForegroundColor Yellow
} else {
    $result = Invoke-AwsCli "elbv2 create-load-balancer --name $albName --subnets $($Config.PUBLIC_SUBNET_1) $($Config.PUBLIC_SUBNET_2) --security-groups $albSgId --scheme internet-facing --type application --ip-address-type ipv4 --tags $tags --output json"
    if ($result) {
        $albResult = $result | ConvertFrom-Json
        $albArn = $albResult.LoadBalancers[0].LoadBalancerArn
        $albDns = $albResult.LoadBalancers[0].DNSName
        Write-Host "  Created ALB: $albArn" -ForegroundColor Cyan
        Write-Host "  DNS Name: $albDns" -ForegroundColor Cyan
    }
}

# Set ALB idle timeout to 600 seconds
Write-Host "Setting ALB idle timeout to 600 seconds..."
Invoke-AwsCli "elbv2 modify-load-balancer-attributes --load-balancer-arn $albArn --attributes Key=idle_timeout.timeout_seconds,Value=600" | Out-Null
Write-Host "  Configured idle timeout" -ForegroundColor Cyan

# Create HTTP Listener with default 503 response
Write-Host "Creating HTTP listener..."
$listenerArn = $null
$existingListener = cmd /c "aws elbv2 describe-listeners --load-balancer-arn $albArn --query Listeners[?Port==``80``].ListenerArn --output text 2>&1"
if ($LASTEXITCODE -eq 0 -and $existingListener -and $existingListener -ne "None") {
    $listenerArn = $existingListener
    Write-Host "  HTTP listener already exists: $listenerArn" -ForegroundColor Yellow
} else {
    # Write default action JSON to temp file to avoid escaping issues
    $defaultActionJson = '[{"Type":"fixed-response","FixedResponseConfig":{"MessageBody":"{\"message\":\"notfound\"}","StatusCode":"503","ContentType":"application/json"}}]'
    $defaultActionFile = [System.IO.Path]::GetTempFileName()
    $defaultActionJson | Out-File $defaultActionFile -Encoding ascii -NoNewline
    $result = Invoke-AwsCli "elbv2 create-listener --load-balancer-arn $albArn --protocol HTTP --port 80 --default-actions file://$defaultActionFile --output json"
    Remove-Item $defaultActionFile -Force
    if ($result) {
        $listenerResult = $result | ConvertFrom-Json
        $listenerArn = $listenerResult.Listeners[0].ListenerArn
        Write-Host "  Created HTTP listener: $listenerArn" -ForegroundColor Cyan
    }
}

# =============================================================================
# Step 4: Create ECS Cluster
# =============================================================================
Write-Host "`n=== Step 4: Creating ECS Cluster ===" -ForegroundColor Green

# Ensure ECS service-linked role exists
Write-Host "Ensuring ECS service-linked role exists..."
$slrResult = cmd /c "aws iam create-service-linked-role --aws-service-name ecs.amazonaws.com 2>&1"
if ($LASTEXITCODE -eq 0) {
    Write-Host "  Created ECS service-linked role" -ForegroundColor Cyan
} else {
    Write-Host "  ECS service-linked role already exists" -ForegroundColor Yellow
}

Write-Host "Creating ECS cluster: $clusterName..."
if (Test-ResourceExists -ResourceType "cluster" -ResourceName $clusterName) {
    Write-Host "  ECS cluster already exists, skipping." -ForegroundColor Yellow
} else {
    $capacityProviders = "FARGATE"
    # Write default strategy to temp file to avoid JSON escaping issues
    $defaultStrategyJson = '[{"capacityProvider":"FARGATE","weight":1,"base":2}]'
    $strategyFile = [System.IO.Path]::GetTempFileName()
    $defaultStrategyJson | Out-File $strategyFile -Encoding ascii -NoNewline
    
    Invoke-AwsCli "ecs create-cluster --cluster-name $clusterName --capacity-providers $capacityProviders --default-capacity-provider-strategy file://$strategyFile --settings name=containerInsights,value=enabled --tags key=Owner,value=$($Config.OWNER_TAG) key=Environment,value=$($Config.ENVIRONMENT_TAG) key=Project,value=$($Config.PROJECT_TAG) key=airid,value=$($Config.AIRID_TAG)" | Out-Null
    
    Remove-Item $strategyFile -Force
    Write-Host "  Created ECS cluster with Container Insights enabled" -ForegroundColor Cyan
}

# =============================================================================
# Step 5: Create Target Groups, Task Definitions, and Services for Each Agent
# =============================================================================
Write-Host "`n=== Step 5: Creating Target Groups, Task Definitions, and Services ===" -ForegroundColor Green

# Load both templates
$templateStandard = Get-Content (Join-Path $ScriptDir "task-definitions\task-definition-standard.template.json") -Raw
$templateBuilder = Get-Content (Join-Path $ScriptDir "task-definitions\task-definition-builder.template.json") -Raw

foreach ($agent in $AgentTypes) {
    $agentType = $agent.Name
    $priority = $agent.Priority
    $templateType = if ($agent.Template) { $agent.Template } else { "standard" }
    $agentSlug = $agentType -replace "-", ""
    
    Write-Host "`n--- Processing agent: $agentType (template: $templateType) ---" -ForegroundColor Magenta
    
    # Target group naming (max 32 chars)
    $tgName = "${prefix}-ih-$agentSlug"
    if ($tgName.Length -gt 32) {
        $tgName = $tgName.Substring(0, 32)
    }
    
    # Task definition family
    $taskFamily = "${prefix}-ih-agent-$agentType"
    
    # Service name
    $serviceName = "${prefix}-ih-agent-$agentType-service"
    
    # CloudWatch log group
    $logGroup = "/ecs/$clusterName/$agentType"
    
    # -------------------------------------------------------------------------
    # 5a: Create CloudWatch Log Group
    # -------------------------------------------------------------------------
    Write-Host "  Creating CloudWatch log group: $logGroup"
    $null = cmd /c "aws logs create-log-group --log-group-name $logGroup --tags Owner=$($Config.OWNER_TAG),Environment=$($Config.ENVIRONMENT_TAG),Project=$($Config.PROJECT_TAG),airid=$($Config.AIRID_TAG) 2>&1"
    
    # -------------------------------------------------------------------------
    # 5b: Create Target Group
    # -------------------------------------------------------------------------
    Write-Host "  Creating target group: $tgName"
    $tgArn = $null
    # Use cmd /c to suppress PowerShell error handling for this check
    $existingTg = cmd /c "aws elbv2 describe-target-groups --names $tgName --query TargetGroups[0].TargetGroupArn --output text 2>&1"
    if ($LASTEXITCODE -eq 0 -and $existingTg -and $existingTg -ne "None" -and $existingTg -notmatch "error") {
        $tgArn = $existingTg
        Write-Host "    Target group already exists: $tgArn" -ForegroundColor Yellow
    } else {
        $tgTags = "$tags Key=AgentType,Value=$agentType"
        $result = Invoke-AwsCli "elbv2 create-target-group --name $tgName --protocol HTTP --port 8000 --vpc-id $($Config.VPC_ID) --health-check-protocol HTTP --health-check-path /api/health --health-check-interval-seconds 15 --health-check-timeout-seconds 5 --healthy-threshold-count 2 --unhealthy-threshold-count 2 --target-type ip --ip-address-type ipv4 --matcher HttpCode=200 --tags $tgTags --output json"
        if ($result) {
            $tgResult = $result | ConvertFrom-Json
            $tgArn = $tgResult.TargetGroups[0].TargetGroupArn
            Write-Host "    Created target group: $tgArn" -ForegroundColor Cyan
        }
    }
    
    # -------------------------------------------------------------------------
    # 5c: Create Listener Rule
    # -------------------------------------------------------------------------
    if ($tgArn -and $listenerArn) {
        Write-Host "  Creating listener rule for /riai/agent/$agentType/* (priority $priority)"
        
        # Check if rule already exists
        $existingRules = cmd /c "aws elbv2 describe-rules --listener-arn $listenerArn --query Rules[?Priority=='$priority'].RuleArn --output text 2>&1"
        if ($LASTEXITCODE -eq 0 -and $existingRules -and $existingRules -ne "None") {
            Write-Host "    Listener rule at priority $priority already exists" -ForegroundColor Yellow
        } else {
            # Write conditions, actions, and transforms to temp files to avoid JSON escaping issues
            # Condition: Match path pattern /riai/agent/<agentType>/*
            $conditionsJson = "[{`"Field`":`"path-pattern`",`"Values`":[`"/riai/agent/$agentType/*`"]}]"
            
            # Action: Forward to target group
            $actionsJson = "[{`"Type`":`"forward`",`"TargetGroupArn`":`"$tgArn`"}]"
            
            # Transform: URL rewrite to strip /riai/agent/<agentType> prefix
            # ^/riai/agent/<agentType>(/.*)?$ -> $1 (keeps only the path after agent type)
            $transformsJson = @"
[{"Type":"url-rewrite","UrlRewriteConfig":{"Rewrites":[{"Regex":"^/riai/agent/$agentType(/.*)?`$","Replace":"`$1"}]}}]
"@
            
            $conditionsFile = [System.IO.Path]::GetTempFileName()
            $actionsFile = [System.IO.Path]::GetTempFileName()
            $transformsFile = [System.IO.Path]::GetTempFileName()
            $conditionsJson | Out-File $conditionsFile -Encoding ascii -NoNewline
            $actionsJson | Out-File $actionsFile -Encoding ascii -NoNewline
            $transformsJson | Out-File $transformsFile -Encoding ascii -NoNewline
            
            Invoke-AwsCli "elbv2 create-rule --listener-arn $listenerArn --priority $priority --conditions file://$conditionsFile --actions file://$actionsFile --transforms file://$transformsFile" | Out-Null
            
            Remove-Item $conditionsFile, $actionsFile, $transformsFile -Force
            Write-Host "    Created listener rule with URL path transform" -ForegroundColor Cyan
        }
    }
    
    # -------------------------------------------------------------------------
    # 5d: Register Task Definition
    # -------------------------------------------------------------------------
    Write-Host "  Registering task definition: $taskFamily"
    
    # Select template based on agent type
    $templateTaskDef = if ($templateType -eq "builder") { $templateBuilder } else { $templateStandard }
    
    # Build replacements hashtable - common values first
    $replacements = @{
        "TASK_FAMILY"         = $taskFamily
        "AWS_ACCOUNT_ID"      = $Config.AWS_ACCOUNT_ID
        "TASK_ROLE_NAME"      = $taskRoleName
        "EXECUTION_ROLE_NAME" = $executionRoleName
        "TASK_CPU"            = $Config.TASK_CPU
        "TASK_MEMORY"         = $Config.TASK_MEMORY
        "ECR_IMAGE"           = $Config.ECR_IMAGE
        "CONTAINER_PORT"      = $Config.CONTAINER_PORT
        "UVICORN_WORKERS"     = $Config.UVICORN_WORKERS
        "AWS_REGION"          = $Config.AWS_REGION
        "AGENT_TYPE"          = $agentType
        "CLUSTER_NAME"        = $clusterName
        "OWNER_TAG"           = $Config.OWNER_TAG
        "ENVIRONMENT_TAG"     = $Config.ENVIRONMENT_TAG
        "PROJECT_TAG"         = $Config.PROJECT_TAG
        "AIRID_TAG"           = $Config.AIRID_TAG
    }
    
    # Add template-specific values
    if ($templateType -eq "builder") {
        $replacements["MODEL_ID_BUILDER"]        = $Config.MODEL_ID_BUILDER
        $replacements["MAX_TOKENS_BUILDER"]      = $Config.MAX_TOKENS_BUILDER
        $replacements["BUILD_MAX_TOKENS"]        = $Config.BUILD_MAX_TOKENS
        $replacements["BEDROCK_CONNECT_TIMEOUT"] = $Config.BEDROCK_CONNECT_TIMEOUT
        $replacements["BEDROCK_READ_TIMEOUT"]    = $Config.BEDROCK_READ_TIMEOUT
        $replacements["ARTIFACT_BUCKET"]         = $Config.ARTIFACT_BUCKET
        $replacements["S3_BUILDS_PREFIX"]        = $Config.S3_BUILDS_PREFIX
        $replacements["BUILDS_BASE_DIR"]         = $Config.BUILDS_BASE_DIR
        $replacements["DEPLOY_TARGET"]           = $Config.DEPLOY_TARGET
        $replacements["LAMBDA_FUNCTION_NAME"]    = $Config.LAMBDA_FUNCTION_NAME
        $replacements["LAMBDA_RUNTIME"]          = $Config.LAMBDA_RUNTIME
        $replacements["LAMBDA_MEMORY"]           = $Config.LAMBDA_MEMORY
        $replacements["LAMBDA_TIMEOUT"]          = $Config.LAMBDA_TIMEOUT
        $replacements["GITLAB_ENABLED"]          = $Config.GITLAB_ENABLED
        $replacements["GITLAB_URL"]              = $Config.GITLAB_URL
        $replacements["GITLAB_PAT"]              = $Config.GITLAB_PAT
        $replacements["GITLAB_NAMESPACE"]        = $Config.GITLAB_NAMESPACE
    } else {
        $replacements["MODEL_ID_STANDARD"]       = $Config.MODEL_ID_STANDARD
        $replacements["MAX_TOKENS_STANDARD"]     = $Config.MAX_TOKENS_STANDARD
    }
    
    # Generate task definition from template
    $taskDefContent = Replace-Placeholders -TemplateContent $templateTaskDef -Replacements $replacements
    
    # Debug: Check for unreplaced placeholders
    if ($taskDefContent -match '\$\{[^}]+\}') {
        Write-Warning "Unreplaced placeholders in task definition:"
        [regex]::Matches($taskDefContent, '\$\{[^}]+\}') | ForEach-Object { Write-Warning "  $_" }
    }
    
    $tempTaskDefFile = [System.IO.Path]::GetTempFileName() + ".json"
    # Use WriteAllText to avoid UTF-8 BOM which AWS CLI can't parse
    [System.IO.File]::WriteAllText($tempTaskDefFile, $taskDefContent)
    
    # Debug: Verify JSON is valid before calling AWS
    try {
        $null = $taskDefContent | ConvertFrom-Json
    } catch {
        Write-Warning "Invalid JSON in task definition: $($_.Exception.Message)"
        Write-Warning "First 500 chars: $($taskDefContent.Substring(0, [Math]::Min(500, $taskDefContent.Length)))"
    }
    
    $result = Invoke-AwsCli "ecs register-task-definition --cli-input-json file://$tempTaskDefFile --output json"
    $taskDefArn = $null
    if ($result) {
        $taskDefResult = $result | ConvertFrom-Json
        $taskDefArn = $taskDefResult.taskDefinition.taskDefinitionArn
        Write-Host "    Registered task definition: $taskDefArn" -ForegroundColor Cyan
    }
    Remove-Item $tempTaskDefFile -Force
    
    # Export task definition to file for reference
    $exportPath = Join-Path $ScriptDir "task-definitions\generated\$taskFamily.json"
    $exportDir = Split-Path $exportPath -Parent
    if (-not (Test-Path $exportDir)) {
        New-Item -ItemType Directory -Path $exportDir -Force | Out-Null
    }
    $taskDefContent | Out-File $exportPath -Encoding utf8
    
    # -------------------------------------------------------------------------
    # 5e: Create ECS Service
    # -------------------------------------------------------------------------
    if ($taskDefArn -and $tgArn -and $ecsSgId) {
        Write-Host "  Creating ECS service: $serviceName"
        
        # Check if service exists
        $existingService = cmd /c "aws ecs describe-services --cluster $clusterName --services $serviceName --query services[?status=='ACTIVE'].serviceName --output text 2>&1"
        if ($LASTEXITCODE -eq 0 -and $existingService -and $existingService -eq $serviceName) {
            Write-Host "    Service already exists, updating..." -ForegroundColor Yellow
            Invoke-AwsCli "ecs update-service --cluster $clusterName --service $serviceName --task-definition $taskDefArn --desired-count $($Config.DESIRED_COUNT) --force-new-deployment" | Out-Null
        } else {
            # Write JSON configs to temp files to avoid escaping issues
            $networkConfigJson = @"
{"awsvpcConfiguration":{"subnets":["$($Config.PRIVATE_SUBNET_1)","$($Config.PRIVATE_SUBNET_2)"],"securityGroups":["$ecsSgId"],"assignPublicIp":"DISABLED"}}
"@
            $loadBalancersJson = @"
[{"targetGroupArn":"$tgArn","containerName":"agent","containerPort":$($Config.CONTAINER_PORT)}]
"@
            $deploymentConfigJson = @"
{"deploymentCircuitBreaker":{"enable":true,"rollback":true},"maximumPercent":200,"minimumHealthyPercent":100}
"@
            $capacityStrategyJson = @"
[{"capacityProvider":"FARGATE","weight":1,"base":2}]
"@
            
            $networkFile = [System.IO.Path]::GetTempFileName()
            $lbFile = [System.IO.Path]::GetTempFileName()
            $deployFile = [System.IO.Path]::GetTempFileName()
            $capacityFile = [System.IO.Path]::GetTempFileName()
            
            $networkConfigJson | Out-File $networkFile -Encoding ascii -NoNewline
            $loadBalancersJson | Out-File $lbFile -Encoding ascii -NoNewline
            $deploymentConfigJson | Out-File $deployFile -Encoding ascii -NoNewline
            $capacityStrategyJson | Out-File $capacityFile -Encoding ascii -NoNewline
            
            $serviceTags = "key=Owner,value=$($Config.OWNER_TAG) key=Environment,value=$($Config.ENVIRONMENT_TAG) key=Project,value=$($Config.PROJECT_TAG) key=AgentType,value=$agentType key=airid,value=$($Config.AIRID_TAG)"
            
            Invoke-AwsCli "ecs create-service --cluster $clusterName --service-name $serviceName --task-definition $taskDefArn --desired-count $($Config.DESIRED_COUNT) --capacity-provider-strategy file://$capacityFile --network-configuration file://$networkFile --load-balancers file://$lbFile --deployment-configuration file://$deployFile --scheduling-strategy REPLICA --enable-ecs-managed-tags --propagate-tags TASK_DEFINITION --tags $serviceTags" | Out-Null
            
            Remove-Item $networkFile, $lbFile, $deployFile, $capacityFile -Force
            Write-Host "    Created ECS service" -ForegroundColor Cyan
        }
    }
}

# =============================================================================
# Summary
# =============================================================================
Write-Host "`n=============================================" -ForegroundColor Green
Write-Host "Deployment Complete!" -ForegroundColor Green
Write-Host "=============================================" -ForegroundColor Green

$albDnsName = cmd /c "aws elbv2 describe-load-balancers --names $albName --query LoadBalancers[0].DNSName --output text 2>&1"
if ($LASTEXITCODE -eq 0 -and $albDnsName) {
    Write-Host "`nALB DNS Name: $albDnsName" -ForegroundColor Cyan
    Write-Host "`nAgent Endpoints:"
    foreach ($agent in $AgentTypes) {
        Write-Host "  - http://$albDnsName/riai/agent/$($agent.Name)/"
    }
}

Write-Host "`nResources Created:" -ForegroundColor Cyan
Write-Host "  - ECS Cluster: $clusterName"
Write-Host "  - IAM Execution Role: $executionRoleName"
Write-Host "  - IAM Task Role: $taskRoleName"
Write-Host "  - ALB: $albName"
Write-Host "  - Security Groups: $albSgName, $ecsSgName"
Write-Host "  - Target Groups: $($AgentTypes.Count) agent target groups"
Write-Host "  - Task Definitions: $($AgentTypes.Count) agent task definitions"
Write-Host "  - Services: $($AgentTypes.Count) agent services"

Write-Host "`nNext Steps:" -ForegroundColor Yellow
Write-Host "  1. Wait for services to reach steady state: aws ecs describe-services --cluster $clusterName --services $($AgentTypes | ForEach-Object { '${prefix}-ih-agent-' + $_.Name + '-service' })"
Write-Host "  2. Check ALB target health: aws elbv2 describe-target-health"
Write-Host "  3. Test endpoints via the ALB DNS name"
