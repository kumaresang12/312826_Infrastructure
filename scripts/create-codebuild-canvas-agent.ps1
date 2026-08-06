<#
.SYNOPSIS
    Creates CodeBuild project and associated resources for Canvas Agent Builder.

.DESCRIPTION
    This script creates the following AWS resources:
    - S3 bucket for build artifacts
    - IAM role and policies for CodeBuild
    - ECR repository for container images
    - CodeBuild project

.PARAMETER Environment
    The environment name prefix (e.g., dev01, demo01, prod01)

.PARAMETER Region
    AWS region where resources will be created (default: us-east-1)

.PARAMETER AwsAccountId
    Target AWS Account ID (optional - will be retrieved from current credentials if not provided)

.PARAMETER DryRun
    If specified, only prints the commands without executing them

.EXAMPLE
    .\create-codebuild-canvas-agent.ps1 -Environment "dev01"
    
.EXAMPLE
    .\create-codebuild-canvas-agent.ps1 -Environment "prod01" -Region "eu-west-1" -DryRun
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
# Configuration - Parameterized values
# ============================================================================
$ProjectName = "$Environment-canvas-agent-builder"
$S3BucketName = "riai-$Environment-builder-agent-artifacts"
$S3SourcePath = "builds_canvas_agent/"
$RoleName = "codebuild-$ProjectName-service-role"
$BasePolicyName = "CodeBuildBasePolicy-$ProjectName-$Region"
$S3PolicyName = "CodeBuildS3ReadOnlyPolicy-$ProjectName-$Region"
$EcrInlinePolicyName = "CodeBuildECR-$ProjectName-$Region"
$EcrRepositoryName = "reinvention-ai/agent-source-code"

# Tags
$Tags = @(
    @{ Key = "Name"; Value = $S3BucketName },
    @{ Key = "EnvironmentName"; Value = $Environment },
    @{ Key = "EnvironmentType"; Value = "development" },
    @{ Key = "Application"; Value = "canvas" },
    @{ Key = "Product"; Value = "riai" },
    @{ Key = "ClientId"; Value = "riai" },
    @{ Key = "Owner"; Value = "RI.AI SRE Devops Team" },
    @{ Key = "Description"; Value = "Canvas builder agent artefacts storage" },
    @{ Key = "ManagedBy"; Value = "IAC" }
)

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
        [string]$ResourceType,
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
# Step 1: Create S3 Bucket
# ============================================================================

Write-Host "`n========================================" -ForegroundColor Yellow
Write-Host "Step 1: Creating S3 Bucket" -ForegroundColor Yellow
Write-Host "========================================" -ForegroundColor Yellow

# Check if bucket exists
$bucketExists = Test-ResourceExists -ResourceType "S3 Bucket" -Arguments @('s3api', 'head-bucket', '--bucket', $S3BucketName)

if ($bucketExists) {
    Write-Warning "S3 bucket '$S3BucketName' already exists. Skipping creation."
}
else {
    # Create bucket (special handling for us-east-1)
    if ($Region -eq "us-east-1") {
        Invoke-AwsCommand -Arguments @('s3api', 'create-bucket', '--bucket', $S3BucketName, '--region', $Region) `
            -Description "Creating S3 bucket: $S3BucketName"
    }
    else {
        Invoke-AwsCommand -Arguments @('s3api', 'create-bucket', '--bucket', $S3BucketName, '--region', $Region, '--create-bucket-configuration', "LocationConstraint=$Region") `
            -Description "Creating S3 bucket: $S3BucketName"
    }

    # Enable versioning
    Invoke-AwsCommand -Arguments @('s3api', 'put-bucket-versioning', '--bucket', $S3BucketName, '--versioning-configuration', 'Status=Enabled') `
        -Description "Enabling versioning on S3 bucket"

    # Enable encryption
    $encryptionConfig = @{
        Rules = @(
            @{
                ApplyServerSideEncryptionByDefault = @{
                    SSEAlgorithm = "AES256"
                }
                BucketKeyEnabled = $false
            }
        )
    } | ConvertTo-Json -Depth 10
    
    $tempEncryptionFile = Write-TempFile -Content $encryptionConfig
    Invoke-AwsCommand -Arguments @('s3api', 'put-bucket-encryption', '--bucket', $S3BucketName, '--server-side-encryption-configuration', "file://$tempEncryptionFile") `
        -Description "Enabling encryption on S3 bucket"
    Remove-Item $tempEncryptionFile -Force -ErrorAction SilentlyContinue

    # Block public access
    $publicAccessBlock = @{
        BlockPublicAcls = $true
        IgnorePublicAcls = $true
        BlockPublicPolicy = $true
        RestrictPublicBuckets = $true
    } | ConvertTo-Json
    
    $tempPublicAccessFile = Write-TempFile -Content $publicAccessBlock
    Invoke-AwsCommand -Arguments @('s3api', 'put-public-access-block', '--bucket', $S3BucketName, '--public-access-block-configuration', "file://$tempPublicAccessFile") `
        -Description "Blocking public access on S3 bucket"
    Remove-Item $tempPublicAccessFile -Force -ErrorAction SilentlyContinue

    # Add bucket policy (force SSL)
    $bucketPolicy = @{
        Version = "2012-10-17"
        Statement = @(
            @{
                Sid = "ForceSSLOnlyAccess"
                Effect = "Deny"
                Principal = @{ AWS = "*" }
                Action = "s3:*"
                Resource = "arn:aws:s3:::$S3BucketName"
                Condition = @{
                    Bool = @{
                        "aws:SecureTransport" = "false"
                    }
                }
            }
        )
    } | ConvertTo-Json -Depth 10
    
    $tempBucketPolicyFile = Write-TempFile -Content $bucketPolicy
    Invoke-AwsCommand -Arguments @('s3api', 'put-bucket-policy', '--bucket', $S3BucketName, '--policy', "file://$tempBucketPolicyFile") `
        -Description "Adding bucket policy to enforce SSL"
    Remove-Item $tempBucketPolicyFile -Force -ErrorAction SilentlyContinue

    # Add tags
    $tagsJson = @{ TagSet = $Tags } | ConvertTo-Json -Depth 5
    
    $tempTagsFile = Write-TempFile -Content $tagsJson
    Invoke-AwsCommand -Arguments @('s3api', 'put-bucket-tagging', '--bucket', $S3BucketName, '--tagging', "file://$tempTagsFile") `
        -Description "Adding tags to S3 bucket"
    Remove-Item $tempTagsFile -Force -ErrorAction SilentlyContinue

    # Create the source folder
    Invoke-AwsCommand -Arguments @('s3api', 'put-object', '--bucket', $S3BucketName, '--key', $S3SourcePath) `
        -Description "Creating source folder in S3 bucket"

    Write-Success "S3 bucket created successfully"
}

# ============================================================================
# Step 2: Create IAM Role
# ============================================================================

Write-Host "`n========================================" -ForegroundColor Yellow
Write-Host "Step 2: Creating IAM Role" -ForegroundColor Yellow
Write-Host "========================================" -ForegroundColor Yellow

# Check if role exists
$roleExists = Test-ResourceExists -ResourceType "IAM Role" -Arguments @('iam', 'get-role', '--role-name', $RoleName)

if ($roleExists) {
    Write-Warning "IAM role '$RoleName' already exists. Skipping creation."
}
else {
    # Create assume role policy document
    $assumeRolePolicy = @{
        Version = "2012-10-17"
        Statement = @(
            @{
                Effect = "Allow"
                Principal = @{
                    Service = "codebuild.amazonaws.com"
                }
                Action = "sts:AssumeRole"
            }
        )
    } | ConvertTo-Json -Depth 5
    
    $tempPolicyFile = Write-TempFile -Content $assumeRolePolicy
    
    Invoke-AwsCommand -Arguments @('iam', 'create-role', '--role-name', $RoleName, '--path', '/service-role/', '--assume-role-policy-document', "file://$tempPolicyFile") `
        -Description "Creating IAM role: $RoleName"
    
    Remove-Item $tempPolicyFile -Force -ErrorAction SilentlyContinue
    Write-Success "IAM role created successfully"
}

# ============================================================================
# Step 3: Create IAM Policies
# ============================================================================

Write-Host "`n========================================" -ForegroundColor Yellow
Write-Host "Step 3: Creating IAM Policies" -ForegroundColor Yellow
Write-Host "========================================" -ForegroundColor Yellow

# Base Policy
$basePolicyArn = "arn:aws:iam::${AwsAccountId}:policy/service-role/$BasePolicyName"
$basePolicyExists = Test-ResourceExists -ResourceType "IAM Policy" -Arguments @('iam', 'get-policy', '--policy-arn', $basePolicyArn)

if ($basePolicyExists) {
    Write-Warning "IAM policy '$BasePolicyName' already exists. Skipping creation."
}
else {
    $basePolicyDocument = @{
        Version = "2012-10-17"
        Statement = @(
            @{
                Effect = "Allow"
                Resource = @(
                    "arn:aws:logs:${Region}:${AwsAccountId}:log-group:/aws/codebuild/$ProjectName"
                    "arn:aws:logs:${Region}:${AwsAccountId}:log-group:/aws/codebuild/${ProjectName}:*"
                )
                Action = @(
                    "logs:CreateLogGroup"
                    "logs:CreateLogStream"
                    "logs:PutLogEvents"
                )
            },
            @{
                Effect = "Allow"
                Resource = @(
                    "arn:aws:s3:::codepipeline-${Region}-*"
                )
                Action = @(
                    "s3:PutObject"
                    "s3:GetObject"
                    "s3:GetObjectVersion"
                    "s3:GetBucketAcl"
                    "s3:GetBucketLocation"
                )
            },
            @{
                Effect = "Allow"
                Action = @(
                    "codebuild:CreateReportGroup"
                    "codebuild:CreateReport"
                    "codebuild:UpdateReport"
                    "codebuild:BatchPutTestCases"
                    "codebuild:BatchPutCodeCoverages"
                )
                Resource = @(
                    "arn:aws:codebuild:${Region}:${AwsAccountId}:report-group/${ProjectName}-*"
                )
            }
        )
    } | ConvertTo-Json -Depth 10
    
    $tempBasePolicyFile = Write-TempFile -Content $basePolicyDocument
    Invoke-AwsCommand -Arguments @('iam', 'create-policy', '--policy-name', $BasePolicyName, '--path', '/service-role/', '--policy-document', "file://$tempBasePolicyFile", '--description', 'Policy used in trust relationship with CodeBuild') `
        -Description "Creating base IAM policy: $BasePolicyName"
    Remove-Item $tempBasePolicyFile -Force -ErrorAction SilentlyContinue
    
    Write-Success "Base IAM policy created successfully"
}

# S3 Read-Only Policy
$s3PolicyArn = "arn:aws:iam::${AwsAccountId}:policy/service-role/$S3PolicyName"
$s3PolicyExists = Test-ResourceExists -ResourceType "IAM Policy" -Arguments @('iam', 'get-policy', '--policy-arn', $s3PolicyArn)

if ($s3PolicyExists) {
    Write-Warning "IAM policy '$S3PolicyName' already exists. Skipping creation."
}
else {
    $s3PolicyDocument = @{
        Version = "2012-10-17"
        Statement = @(
            @{
                Effect = "Allow"
                Action = @(
                    "s3:GetObject"
                    "s3:GetObjectVersion"
                )
                Resource = @(
                    "arn:aws:s3:::${S3BucketName}/builds_canvas_agent"
                    "arn:aws:s3:::${S3BucketName}/builds_canvas_agent/*"
                )
            },
            @{
                Effect = "Allow"
                Resource = @(
                    "arn:aws:s3:::$S3BucketName"
                )
                Action = @(
                    "s3:ListBucket"
                    "s3:GetBucketAcl"
                    "s3:GetBucketLocation"
                )
            }
        )
    } | ConvertTo-Json -Depth 10
    
    $tempS3PolicyFile = Write-TempFile -Content $s3PolicyDocument
    Invoke-AwsCommand -Arguments @('iam', 'create-policy', '--policy-name', $S3PolicyName, '--path', '/service-role/', '--policy-document', "file://$tempS3PolicyFile") `
        -Description "Creating S3 IAM policy: $S3PolicyName"
    Remove-Item $tempS3PolicyFile -Force -ErrorAction SilentlyContinue
    
    Write-Success "S3 IAM policy created successfully"
}

# ============================================================================
# Step 4: Attach Policies to Role
# ============================================================================

Write-Host "`n========================================" -ForegroundColor Yellow
Write-Host "Step 4: Attaching Policies to Role" -ForegroundColor Yellow
Write-Host "========================================" -ForegroundColor Yellow

Invoke-AwsCommand -Arguments @('iam', 'attach-role-policy', '--role-name', $RoleName, '--policy-arn', $basePolicyArn) `
    -Description "Attaching base policy to role" -IgnoreErrors

Invoke-AwsCommand -Arguments @('iam', 'attach-role-policy', '--role-name', $RoleName, '--policy-arn', $s3PolicyArn) `
    -Description "Attaching S3 policy to role" -IgnoreErrors

# Add inline ECR policy
$ecrInlinePolicy = @{
    Version = "2012-10-17"
    Statement = @(
        @{
            Effect = "Allow"
            Action = @(
                "ecr:GetAuthorizationToken"
            )
            Resource = "*"
        },
        @{
            Effect = "Allow"
            Action = @(
                "ecr:BatchCheckLayerAvailability"
                "ecr:InitiateLayerUpload"
                "ecr:UploadLayerPart"
                "ecr:CompleteLayerUpload"
                "ecr:PutImage"
                "ecr:BatchGetImage"
                "ecr:GetDownloadUrlForLayer"
            )
            Resource = "arn:aws:ecr:${Region}:${AwsAccountId}:repository/$EcrRepositoryName"
        }
    )
} | ConvertTo-Json -Depth 10

$tempEcrPolicyFile = Write-TempFile -Content $ecrInlinePolicy
Invoke-AwsCommand -Arguments @('iam', 'put-role-policy', '--role-name', $RoleName, '--policy-name', $EcrInlinePolicyName, '--policy-document', "file://$tempEcrPolicyFile") `
    -Description "Adding inline ECR policy to role"
Remove-Item $tempEcrPolicyFile -Force -ErrorAction SilentlyContinue

Write-Success "Policies attached to role successfully"

# ============================================================================
# Step 5: Create ECR Repository
# ============================================================================

Write-Host "`n========================================" -ForegroundColor Yellow
Write-Host "Step 5: Creating ECR Repository" -ForegroundColor Yellow
Write-Host "========================================" -ForegroundColor Yellow

$ecrExists = Test-ResourceExists -ResourceType "ECR Repository" -Arguments @('ecr', 'describe-repositories', '--repository-names', $EcrRepositoryName, '--region', $Region)

if ($ecrExists) {
    Write-Warning "ECR repository '$EcrRepositoryName' already exists. Skipping creation."
}
else {
    $ecrTags = @(
        @{ Key = "EnvironmentName"; Value = $Environment },
        @{ Key = "Application"; Value = "canvas" },
        @{ Key = "Product"; Value = "riai" }
    ) | ConvertTo-Json
    
    $tempEcrTagsFile = Write-TempFile -Content $ecrTags
    Invoke-AwsCommand -Arguments @('ecr', 'create-repository', '--repository-name', $EcrRepositoryName, '--region', $Region, '--image-tag-mutability', 'MUTABLE', '--encryption-configuration', 'encryptionType=AES256', '--tags', "file://$tempEcrTagsFile") `
        -Description "Creating ECR repository: $EcrRepositoryName"
    Remove-Item $tempEcrTagsFile -Force -ErrorAction SilentlyContinue
    
    Write-Success "ECR repository created successfully"
}

# Add ECR repository policy to allow Lambda to pull images
Write-Info "Setting ECR repository policy for Lambda access..."
$ecrRepositoryPolicy = @{
    Version = "2012-10-17"
    Statement = @(
        @{
            Sid = "LambdaECRImageRetrievalPolicy"
            Effect = "Allow"
            Principal = @{
                Service = "lambda.amazonaws.com"
            }
            Action = @(
                "ecr:BatchGetImage"
                "ecr:GetDownloadUrlForLayer"
                "ecr:BatchCheckLayerAvailability"
            )
            Condition = @{
                StringLike = @{
                    "aws:sourceArn" = "arn:aws:lambda:${Region}:${AwsAccountId}:function:*"
                }
            }
        }
    )
} | ConvertTo-Json -Depth 10

$tempEcrRepoPolicyFile = Write-TempFile -Content $ecrRepositoryPolicy
Invoke-AwsCommand -Arguments @('ecr', 'set-repository-policy', '--repository-name', $EcrRepositoryName, '--region', $Region, '--policy-text', "file://$tempEcrRepoPolicyFile") `
    -Description "Setting ECR repository policy for Lambda access"
Remove-Item $tempEcrRepoPolicyFile -Force -ErrorAction SilentlyContinue

Write-Success "ECR repository policy set successfully"

# ============================================================================
# Step 6: Create CodeBuild Project
# ============================================================================

Write-Host "`n========================================" -ForegroundColor Yellow
Write-Host "Step 6: Creating CodeBuild Project" -ForegroundColor Yellow
Write-Host "========================================" -ForegroundColor Yellow

# Check if project exists by looking at the projectsNotFound array
$projectCheck = aws codebuild batch-get-projects --names $ProjectName --region $Region --output json 2>&1 | ConvertFrom-Json
$codebuildExists = ($projectCheck.projects.Count -gt 0)

if ($codebuildExists) {
    Write-Warning "CodeBuild project '$ProjectName' already exists. Skipping creation."
}
else {
    # Create CodeBuild project configuration
    $buildspec = @"
version: 0.2

phases:
  build:
    commands:
       - echo "Hi"
"@

    $codebuildConfig = @{
        name = $ProjectName
        source = @{
            type = "S3"
            location = "$S3BucketName/$S3SourcePath"
            buildspec = $buildspec
            insecureSsl = $false
        }
        artifacts = @{
            type = "NO_ARTIFACTS"
        }
        cache = @{
            type = "NO_CACHE"
        }
        environment = @{
            type = "LINUX_CONTAINER"
            image = "aws/codebuild/amazonlinux-x86_64-standard:6.0"
            computeType = "BUILD_GENERAL1_MEDIUM"
            environmentVariables = @()
            privilegedMode = $false
            imagePullCredentialsType = "CODEBUILD"
        }
        serviceRole = "arn:aws:iam::${AwsAccountId}:role/service-role/$RoleName"
        timeoutInMinutes = 60
        queuedTimeoutInMinutes = 480
        encryptionKey = "arn:aws:kms:${Region}:${AwsAccountId}:alias/aws/s3"
        logsConfig = @{
            cloudWatchLogs = @{
                status = "ENABLED"
            }
            s3Logs = @{
                status = "DISABLED"
                encryptionDisabled = $false
            }
        }
    } | ConvertTo-Json -Depth 10

    # Write config to temp file to avoid PowerShell escaping issues
    $tempConfigFile = Write-TempFile -Content $codebuildConfig
    
    Invoke-AwsCommand -Arguments @('codebuild', 'create-project', '--region', $Region, '--cli-input-json', "file://$tempConfigFile") `
        -Description "Creating CodeBuild project: $ProjectName"
    
    # Clean up temp file
    Remove-Item $tempConfigFile -Force -ErrorAction SilentlyContinue
    
    Write-Success "CodeBuild project created successfully"
}

# ============================================================================
# Summary
# ============================================================================

Write-Host "`n========================================" -ForegroundColor Green
Write-Host "Summary" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Green

Write-Host @"

Resources created/verified for environment: $Environment

  S3 Bucket:        $S3BucketName
  IAM Role:         $RoleName
  Base Policy:      $BasePolicyName
  S3 Policy:        $S3PolicyName
  ECR Inline Policy: $EcrInlinePolicyName
  ECR Repository:   $EcrRepositoryName
  CodeBuild Project: $ProjectName

To start a build:
  aws codebuild start-build --project-name $ProjectName --region $Region

To view project details:
  aws codebuild batch-get-projects --names $ProjectName --region $Region

"@

if ($DryRun) {
    Write-Warning "This was a DRY RUN. No resources were actually created."
}
