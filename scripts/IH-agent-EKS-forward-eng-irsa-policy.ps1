<#
.SYNOPSIS
    Creates the Integration Hub forward-engineering agents IRSA IAM policy, role, attachment, and SSM parameter.

.DESCRIPTION
    This script creates the following AWS resources:
    - IAM Policy   : <Environment>-integration-hub-forward-eng-agents-irsaPolicy
    - IAM Role     : <Environment>-integration-hub-forward-eng-agents-irsa (IRSA trust)
    - Policy attachment linking the policy to the role
    - SSM Parameter: /<Environment>/<ClientId>/<Application>/<Subsystem>/irsa_role_arn

.PARAMETER Environment
    The environment name prefix (e.g., dev01, qa01, prod01)

.PARAMETER Region
    AWS region where resources will be created (default: us-east-1)

.PARAMETER AwsAccountId
    Target AWS Account ID (optional - will be retrieved from current credentials if not provided)

.PARAMETER OidcProvider
    EKS OIDC provider without the https:// prefix
    (e.g., oidc.eks.us-east-1.amazonaws.com/id/XXXXXXXXXXXX)

.PARAMETER K8sNamespace
    Kubernetes namespace of the ServiceAccount (default: ih-agent)

.PARAMETER K8sServiceAccount
    Kubernetes ServiceAccount name to bind to the role (default: agents-serviceaccount)

.PARAMETER ClientId
    Client identifier used in SSM paths and tags (default: riai)

.PARAMETER Product
    Product tag value (default: riai)

.PARAMETER Application
    Application tag value and SSM path segment (default: integration_hub)

.PARAMETER Subsystem
    Subsystem tag value and SSM path segment (default: ih-agents)

.PARAMETER Owner
    Owner tag value (default: RI.AI SRE Devops Team)

.PARAMETER S3ArtifactsBucket
    Artifacts S3 bucket name (default: builder-agent-artefacts)

.PARAMETER DryRun
    If specified, only prints the commands without executing them

.EXAMPLE
    .\IH-agent-EKS-forward-eng-irsa-policy.ps1 -Environment "dev01" -OidcProvider "oidc.eks.us-east-1.amazonaws.com/id/2DFB35319293003FE6BD7C2929EC3983"

.EXAMPLE
    .\IH-agent-EKS-forward-eng-irsa-policy.ps1 -Environment "prod01" -OidcProvider "oidc.eks.us-east-1.amazonaws.com/id/XXXX" -DryRun
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern("^[a-z0-9]+$")]
    [string]$Environment,

    [Parameter(Mandatory = $false)]
    [string]$Region = "us-east-1",

    [Parameter(Mandatory = $false)]
    [string]$AwsAccountId,

    [Parameter(Mandatory = $true)]
    [string]$OidcProvider,

    [Parameter(Mandatory = $false)]
    [string]$K8sNamespace = "ih-agent",

    [Parameter(Mandatory = $false)]
    [string]$K8sServiceAccount = "agents-serviceaccount",

    [Parameter(Mandatory = $false)]
    [string]$ClientId = "riai",

    [Parameter(Mandatory = $false)]
    [string]$Product = "riai",

    [Parameter(Mandatory = $false)]
    [string]$Application = "integration_hub",

    [Parameter(Mandatory = $false)]
    [string]$Subsystem = "ih-agents",

    [Parameter(Mandatory = $false)]
    [string]$Owner = "RI.AI SRE Devops Team",

    [Parameter(Mandatory = $false)]
    [string]$S3ArtifactsBucket = "builder-agent-artefacts",

    [Parameter(Mandatory = $false)]
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"

# UTF-8 encoding without BOM for AWS CLI compatibility
$Utf8NoBom = New-Object System.Text.UTF8Encoding $false

function Write-TempFile {
    param([string]$Content)
    $tempFile = [System.IO.Path]::GetTempFileName()
    [System.IO.File]::WriteAllText($tempFile, $Content, $Utf8NoBom)
    return $tempFile
}

# ============================================================================
# Helper Functions
# ============================================================================

function Write-Info {
    param([string]$Message)
    Write-Host "[INFO] $Message" -ForegroundColor Cyan
}

function Write-Success {
    param([string]$Message)
    Write-Host "[SUCCESS] $Message" -ForegroundColor Green
}

function Write-Warning {
    param([string]$Message)
    Write-Host "[WARNING] $Message" -ForegroundColor Yellow
}

function Write-Error {
    param([string]$Message)
    Write-Host "[ERROR] $Message" -ForegroundColor Red
}

function Invoke-AwsCommand {
    param(
        [string[]]$Arguments,
        [string]$Description,
        [switch]$IgnoreErrors
    )

    Write-Info $Description
    if ($DryRun) {
        # Arguments are passed as an array to the AWS CLI; joined here only for display.
        Write-Host "[DRY-RUN] aws $($Arguments -join ' ')" -ForegroundColor Magenta
        return $null
    }

    try {
        $result = & aws @Arguments 2>&1
        if ($LASTEXITCODE -ne 0 -and -not $IgnoreErrors) {
            throw "Command failed: $result"
        }
        return $result
    }
    catch {
        if (-not $IgnoreErrors) {
            throw $_
        }
        Write-Warning "Command failed (ignored): $_"
        return $null
    }
}

function Test-ResourceExists {
    param(
        [string[]]$Arguments
    )

    try {
        $null = & aws @Arguments 2>&1
        return ($LASTEXITCODE -eq 0)
    }
    catch {
        return $false
    }
}

# ============================================================================
# Get AWS Account ID
# ============================================================================

if (-not $AwsAccountId) {
    Write-Info "Retrieving AWS Account ID from current credentials..."
    $callerIdentity = aws sts get-caller-identity --output json | ConvertFrom-Json
    $AwsAccountId = $callerIdentity.Account
    Write-Info "Using AWS Account ID: $AwsAccountId"
}

# ============================================================================
# Configuration - Derived resource names (built from parameters)
# ============================================================================

$PolicyName = "$Environment-integration-hub-forward-eng-agents-irsaPolicy"
$PolicyDescription = "Permissions for Integration Hub forward-engineering agents: Bedrock invoke, S3 artifacts, Lambda deployment, scoped IAM, and CloudWatch Logs"

$RoleName = "$Environment-integration-hub-forward-eng-agents-irsa"
$RoleArn = "arn:aws:iam::${AwsAccountId}:role/$RoleName"
$PolicyArn = "arn:aws:iam::${AwsAccountId}:policy/$PolicyName"

$ParameterName = "/$Environment/$ClientId/$Application/$Subsystem/irsa_role_arn"
$ParameterDescription = "IAM role ARN for Integration Hub forward-engineering agents IRSA - annotate ServiceAccount $K8sServiceAccount in namespace $K8sNamespace"

# Common tag set
$Tags = @(
    @{ Key = "Application"; Value = $Application },
    @{ Key = "ClientId"; Value = $ClientId },
    @{ Key = "EnvironmentName"; Value = $Environment },
    @{ Key = "ManagedBy"; Value = "IAC" },
    @{ Key = "Owner"; Value = $Owner },
    @{ Key = "Product"; Value = $Product },
    @{ Key = "Subsystem"; Value = $Subsystem }
)

Write-Host "`n================================================================" -ForegroundColor Yellow
Write-Host "  Starting End-to-End IAM + SSM Deployment" -ForegroundColor Yellow
Write-Host "================================================================" -ForegroundColor Yellow
Write-Host "  Account ID   : $AwsAccountId"
Write-Host "  Region       : $Region"
Write-Host "  Policy Name  : $PolicyName"
Write-Host "  Role Name    : $RoleName"
Write-Host "  OIDC Provider: $OidcProvider"
Write-Host "  K8s Namespace: $K8sNamespace"
Write-Host "  Service Acct : $K8sServiceAccount"
Write-Host "  SSM Parameter: $ParameterName"
Write-Host "================================================================`n" -ForegroundColor Yellow

# ============================================================================
# Step 1: Create the IAM Policy
# ============================================================================

Write-Host "`n========================================" -ForegroundColor Yellow
Write-Host "Step 1: Creating IAM Policy" -ForegroundColor Yellow
Write-Host "========================================" -ForegroundColor Yellow

$policyExists = Test-ResourceExists -Arguments @('iam', 'get-policy', '--policy-arn', $PolicyArn)

if ($policyExists) {
    Write-Warning "IAM policy '$PolicyName' already exists. Skipping creation."
}
else {
    $policyDocument = @{
        Version = "2012-10-17"
        Statement = @(
            @{
                Sid = "BedrockInvokeApprovedModels"
                Effect = "Allow"
                Action = @(
                    "bedrock:InvokeModel"
                    "bedrock:InvokeModelWithResponseStream"
                )
                Resource = @(
                    "arn:aws:bedrock:${Region}::foundation-model/amazon.titan-embed-text-v2:0"
                    "arn:aws:bedrock:*::foundation-model/anthropic.claude-sonnet-4-5-20250929-v1:0"
                    "arn:aws:bedrock:*::foundation-model/anthropic.claude-opus-4-5-20251101-v1:0"
                    "arn:aws:bedrock:${Region}:${AwsAccountId}:inference-profile/us.anthropic.claude-sonnet-4-5-20250929-v1:0"
                    "arn:aws:bedrock:${Region}:${AwsAccountId}:inference-profile/global.anthropic.claude-sonnet-4-5-20250929-v1:0"
                    "arn:aws:bedrock:${Region}:${AwsAccountId}:inference-profile/us.anthropic.claude-opus-4-5-20251101-v1:0"
                )
            },
            @{
                Sid = "S3ArtifactsBucketAccess"
                Effect = "Allow"
                Action = @(
                    "s3:PutObject"
                    "s3:GetObject"
                    "s3:DeleteObject"
                )
                Resource = "arn:aws:s3:::${S3ArtifactsBucket}/*"
            },
            @{
                Sid = "S3ArtifactsBucketList"
                Effect = "Allow"
                Action = "s3:ListBucket"
                Resource = "arn:aws:s3:::${S3ArtifactsBucket}"
            },
            @{
                Sid = "LambdaManageAppFunctions"
                Effect = "Allow"
                Action = @(
                    "lambda:CreateFunction"
                    "lambda:UpdateFunctionCode"
                    "lambda:UpdateFunctionConfiguration"
                    "lambda:GetFunction"
                    "lambda:GetFunctionConfiguration"
                    "lambda:PublishVersion"
                    "lambda:ListVersionsByFunction"
                    "lambda:GetFunctionUrlConfig"
                    "lambda:CreateFunctionUrlConfig"
                    "lambda:UpdateFunctionUrlConfig"
                    "lambda:DeleteFunctionUrlConfig"
                    "lambda:AddPermission"
                    "lambda:RemovePermission"
                    "lambda:GetPolicy"
                )
                Resource = "arn:aws:lambda:${Region}:${AwsAccountId}:function:agent-deployed-app"
            },
            @{
                Sid = "IAMReadAndPassExecutionRole"
                Effect = "Allow"
                Action = @(
                    "iam:GetRole"
                    "iam:PassRole"
                )
                Resource = "arn:aws:iam::${AwsAccountId}:role/lambdaExecutionRole"
                Condition = @{
                    StringEquals = @{
                        "iam:PassedToService" = "lambda.amazonaws.com"
                    }
                }
            },
            @{
                Sid = "IAMCreateAndManagePrefixedRoles"
                Effect = "Allow"
                Action = @(
                    "iam:CreateRole"
                    "iam:AttachRolePolicy"
                    "iam:PutRolePolicy"
                )
                Resource = "arn:aws:iam::${AwsAccountId}:role/ih-agent-*"
            },
            @{
                Sid = "CloudWatchLogsForAppFunctions"
                Effect = "Allow"
                Action = @(
                    "logs:CreateLogGroup"
                    "logs:CreateLogStream"
                    "logs:PutLogEvents"
                    "logs:DescribeLogGroups"
                )
                Resource = "arn:aws:logs:${Region}:${AwsAccountId}:log-group:/ecs/$Environment-$Subsystem*"
            }
        )
    } | ConvertTo-Json -Depth 10

    $tempPolicyFile = Write-TempFile -Content $policyDocument

    # Each tag is a discrete argument, so values with spaces need no shell quoting.
    $tagsArg = $Tags | ForEach-Object { "Key=$($_.Key),Value=$($_.Value)" }
    $createPolicyArgs = @('iam', 'create-policy', '--policy-name', $PolicyName, '--path', '/', '--description', $PolicyDescription, '--policy-document', "file://$tempPolicyFile", '--tags') + $tagsArg + @('--query', 'Policy.Arn', '--output', 'text')
    Invoke-AwsCommand -Arguments $createPolicyArgs `
        -Description "Creating IAM policy: $PolicyName"

    Remove-Item $tempPolicyFile -Force -ErrorAction SilentlyContinue
    Write-Success "IAM policy created: $PolicyArn"
}

# ============================================================================
# Step 2: Create the IAM Role (IRSA trust)
# ============================================================================

Write-Host "`n========================================" -ForegroundColor Yellow
Write-Host "Step 2: Creating IAM Role" -ForegroundColor Yellow
Write-Host "========================================" -ForegroundColor Yellow

$roleExists = Test-ResourceExists -Arguments @('iam', 'get-role', '--role-name', $RoleName)

if ($roleExists) {
    Write-Warning "IAM role '$RoleName' already exists. Skipping creation."
}
else {
    $trustPolicy = @{
        Version = "2012-10-17"
        Statement = @(
            @{
                Effect = "Allow"
                Principal = @{
                    Federated = "arn:aws:iam::${AwsAccountId}:oidc-provider/$OidcProvider"
                }
                Action = "sts:AssumeRoleWithWebIdentity"
                Condition = @{
                    StringEquals = @{
                        "${OidcProvider}:sub" = "system:serviceaccount:${K8sNamespace}:${K8sServiceAccount}"
                        "${OidcProvider}:aud" = "sts.amazonaws.com"
                    }
                }
            }
        )
    } | ConvertTo-Json -Depth 10

    $tempTrustFile = Write-TempFile -Content $trustPolicy

    # Each tag is a discrete argument, so values with spaces need no shell quoting.
    $tagsArg = ($Tags + @(@{ Key = "Name"; Value = $RoleName })) | ForEach-Object { "Key=$($_.Key),Value=$($_.Value)" }
    $createRoleArgs = @('iam', 'create-role', '--role-name', $RoleName, '--path', '/', '--assume-role-policy-document', "file://$tempTrustFile", '--max-session-duration', '3600', '--tags') + $tagsArg + @('--output', 'text')
    Invoke-AwsCommand -Arguments $createRoleArgs `
        -Description "Creating IAM role: $RoleName"

    Remove-Item $tempTrustFile -Force -ErrorAction SilentlyContinue
    Write-Success "IAM role created: $RoleName"
}

# ============================================================================
# Step 3: Attach Policy to Role
# ============================================================================

Write-Host "`n========================================" -ForegroundColor Yellow
Write-Host "Step 3: Attaching Policy to Role" -ForegroundColor Yellow
Write-Host "========================================" -ForegroundColor Yellow

Invoke-AwsCommand -Arguments @('iam', 'attach-role-policy', '--role-name', $RoleName, '--policy-arn', $PolicyArn) `
    -Description "Attaching policy to role" -IgnoreErrors

Write-Success "Policy attached to role successfully"

# ============================================================================
# Step 4: Create SSM Parameter
# ============================================================================

Write-Host "`n========================================" -ForegroundColor Yellow
Write-Host "Step 4: Creating SSM Parameter" -ForegroundColor Yellow
Write-Host "========================================" -ForegroundColor Yellow

$ssmTagsArg = $Tags | ForEach-Object { "Key=$($_.Key),Value=$($_.Value)" }
$putParameterArgs = @('ssm', 'put-parameter', '--region', $Region, '--name', $ParameterName, '--description', $ParameterDescription, '--value', $RoleArn, '--type', 'String', '--tags') + $ssmTagsArg
Invoke-AwsCommand -Arguments $putParameterArgs `
    -Description "Creating SSM parameter: $ParameterName"

Write-Success "SSM parameter created successfully"

# ============================================================================
# Verification
# ============================================================================

Write-Host "`n========================================" -ForegroundColor Yellow
Write-Host "Verification" -ForegroundColor Yellow
Write-Host "========================================" -ForegroundColor Yellow

Invoke-AwsCommand -Arguments @('iam', 'list-attached-role-policies', '--role-name', $RoleName, '--query', 'AttachedPolicies[*].{PolicyName:PolicyName,PolicyArn:PolicyArn}', '--output', 'table') `
    -Description "Verifying attached policies on role" -IgnoreErrors

Invoke-AwsCommand -Arguments @('ssm', 'get-parameter', '--region', $Region, '--name', $ParameterName, '--query', 'Parameter.{Name:Name,Type:Type,Version:Version,ARN:ARN}', '--output', 'table') `
    -Description "Verifying SSM parameter" -IgnoreErrors

# ============================================================================
# Summary
# ============================================================================

Write-Host "`n========================================" -ForegroundColor Green
Write-Host "Summary" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Green

Write-Host @"

Resources created/verified for environment: $Environment

  IAM Policy     : $PolicyName
  Policy ARN     : $PolicyArn
  IAM Role       : $RoleName
  Role ARN       : $RoleArn
  SSM Parameter  : $ParameterName
  SSM Value      : $RoleArn

Next Step: Annotate your Kubernetes ServiceAccount with:
  kubectl annotate serviceaccount $K8sServiceAccount ``
    -n $K8sNamespace ``
    eks.amazonaws.com/role-arn=$RoleArn

"@

if ($DryRun) {
    Write-Warning "This was a DRY RUN. No resources were actually created."
}
