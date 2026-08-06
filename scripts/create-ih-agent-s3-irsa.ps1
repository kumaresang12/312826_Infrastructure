<#
.SYNOPSIS
    Creates S3 bucket and IRSA role for Integration Hub Agents.

.DESCRIPTION
    This script creates the following AWS resources:
    - S3 bucket for code analyser artifacts
    - IAM role with IRSA (IAM Roles for Service Accounts) for EKS
    - IAM policies for S3 read/write and Bedrock access

.PARAMETER Environment
    The environment name prefix (e.g., dev01, demo01, prod01)

.PARAMETER Region
    AWS region where resources will be created (default: us-east-1)

.PARAMETER AwsAccountId
    Target AWS Account ID (optional - will be retrieved from current credentials if not provided)

.PARAMETER DryRun
    If specified, only prints the commands without executing them

.EXAMPLE
    .\create-ih-agent-s3-irsa.ps1 -Environment "dev01"
    
.EXAMPLE
    .\create-ih-agent-s3-irsa.ps1 -Environment "prod01" -Region "eu-west-1" -DryRun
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

    # Provide the EKS OIDC issuer URL directly to skip the eks:describe-cluster call
    # (useful when the EKS endpoint is unreachable). Example:
    # https://oidc.eks.us-east-1.amazonaws.com/id/EXAMPLE123456789
    [Parameter(Mandatory = $false)]
    [string]$OidcIssuer,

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
$S3BucketName = "$Environment-code-analyser-bucket"
$EksClusterName = "$Environment-riai-eks"
$Namespace = "ih-agent"
$ServiceAccountName = "ih-agent-s3"
$RoleName = "$Environment-code-analyser-irsa"
$S3PolicyName = "$Environment-code-analyser-s3-policy"
$BedrockPolicyName = "$Environment-code-analyser-bedrock-policy"

# Tags
$Tags = @(
    @{ Key = "Name"; Value = $S3BucketName },
    @{ Key = "EnvironmentName"; Value = $Environment },
    @{ Key = "EnvironmentType"; Value = "development" },
    @{ Key = "Application"; Value = "ih-agent" },
    @{ Key = "Product"; Value = "riai" },
    @{ Key = "ClientId"; Value = "riai" },
    @{ Key = "Owner"; Value = "RI.AI SRE Devops Team" },
    @{ Key = "Description"; Value = "Integration Hub Agent code analyser storage" },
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
                Resource = @(
                    "arn:aws:s3:::$S3BucketName"
                    "arn:aws:s3:::$S3BucketName/*"
                )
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

    Write-Success "S3 bucket created successfully"
}

# ============================================================================
# Step 2: Get EKS OIDC Provider
# ============================================================================

Write-Host "`n========================================" -ForegroundColor Yellow
Write-Host "Step 2: Getting EKS OIDC Provider" -ForegroundColor Yellow
Write-Host "========================================" -ForegroundColor Yellow

Write-Info "Retrieving OIDC provider for EKS cluster: $EksClusterName"

if ($OidcIssuer) {
    Write-Info "Using OIDC issuer supplied via -OidcIssuer (skipping eks:describe-cluster)"
    Write-Info "OIDC Issuer: $OidcIssuer"
}
elseif ($DryRun) {
    Write-Host "[DRY-RUN] aws eks describe-cluster --name $EksClusterName --region $Region --query `"cluster.identity.oidc.issuer`" --output text" -ForegroundColor Magenta
    $OidcIssuer = "https://oidc.eks.$Region.amazonaws.com/id/EXAMPLE123456789"
    Write-Host "[DRY-RUN] Using placeholder OIDC issuer: $OidcIssuer" -ForegroundColor Magenta
}
else {
    $OidcIssuer = aws eks describe-cluster --name $EksClusterName --region $Region --query "cluster.identity.oidc.issuer" --output text
    if ($LASTEXITCODE -ne 0) {
        Write-Error "Failed to get OIDC issuer from EKS cluster $EksClusterName"
        exit 1
    }
    Write-Info "OIDC Issuer: $OidcIssuer"
}

# Extract OIDC provider ID (everything after the last /)
$OidcProviderId = $OidcIssuer -replace "https://", ""
Write-Info "OIDC Provider: $OidcProviderId"

# ============================================================================
# Step 3: Create IAM Role with IRSA Trust Policy
# ============================================================================

Write-Host "`n========================================" -ForegroundColor Yellow
Write-Host "Step 3: Creating IAM Role with IRSA" -ForegroundColor Yellow
Write-Host "========================================" -ForegroundColor Yellow

# Check if role exists
$roleExists = Test-ResourceExists -ResourceType "IAM Role" -Arguments @('iam', 'get-role', '--role-name', $RoleName)

if ($roleExists) {
    Write-Warning "IAM role '$RoleName' already exists. Skipping creation."
}
else {
    # Create assume role policy document for IRSA
    $assumeRolePolicy = @{
        Version = "2012-10-17"
        Statement = @(
            @{
                Effect = "Allow"
                Principal = @{
                    Federated = "arn:aws:iam::${AwsAccountId}:oidc-provider/$OidcProviderId"
                }
                Action = "sts:AssumeRoleWithWebIdentity"
                Condition = @{
                    StringEquals = @{
                        "$($OidcProviderId):aud" = "sts.amazonaws.com"
                        "$($OidcProviderId):sub" = "system:serviceaccount:${Namespace}:${ServiceAccountName}"
                    }
                }
            }
        )
    } | ConvertTo-Json -Depth 10
    
    $tempPolicyFile = Write-TempFile -Content $assumeRolePolicy
    
    Invoke-AwsCommand -Arguments @('iam', 'create-role', '--role-name', $RoleName, '--assume-role-policy-document', "file://$tempPolicyFile", '--description', 'IRSA role for IH Agent S3 access') `
        -Description "Creating IAM role: $RoleName"
    
    Remove-Item $tempPolicyFile -Force -ErrorAction SilentlyContinue
    
    # Add tags to role
    $roleTagsJson = ($Tags | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join " "
    Invoke-AwsCommand -Arguments @('iam', 'tag-role', '--role-name', $RoleName, '--tags', "Key=Name,Value=$RoleName", "Key=EnvironmentName,Value=$Environment", 'Key=Application,Value=ih-agent', 'Key=Product,Value=riai', 'Key=ManagedBy,Value=IAC') `
        -Description "Adding tags to IAM role"
    
    Write-Success "IAM role created successfully"
}

# ============================================================================
# Step 4: Create and Attach S3 Policy
# ============================================================================

Write-Host "`n========================================" -ForegroundColor Yellow
Write-Host "Step 4: Creating S3 Access Policy" -ForegroundColor Yellow
Write-Host "========================================" -ForegroundColor Yellow

$s3PolicyArn = "arn:aws:iam::${AwsAccountId}:policy/$S3PolicyName"
$s3PolicyExists = Test-ResourceExists -ResourceType "IAM Policy" -Arguments @('iam', 'get-policy', '--policy-arn', $s3PolicyArn)

if ($s3PolicyExists) {
    Write-Warning "IAM policy '$S3PolicyName' already exists. Skipping creation."
}
else {
    $s3PolicyDocument = @{
        Version = "2012-10-17"
        Statement = @(
            @{
                Sid = "S3BucketAccess"
                Effect = "Allow"
                Action = @(
                    "s3:ListBucket"
                    "s3:GetBucketLocation"
                    "s3:GetBucketAcl"
                )
                Resource = "arn:aws:s3:::$S3BucketName"
            },
            @{
                Sid = "S3ObjectReadWrite"
                Effect = "Allow"
                Action = @(
                    "s3:GetObject"
                    "s3:GetObjectVersion"
                    "s3:GetObjectAcl"
                    "s3:PutObject"
                    "s3:PutObjectAcl"
                    "s3:DeleteObject"
                    "s3:DeleteObjectVersion"
                )
                Resource = "arn:aws:s3:::$S3BucketName/*"
            }
        )
    } | ConvertTo-Json -Depth 10
    
    $tempS3PolicyFile = Write-TempFile -Content $s3PolicyDocument
    Invoke-AwsCommand -Arguments @('iam', 'create-policy', '--policy-name', $S3PolicyName, '--policy-document', "file://$tempS3PolicyFile", '--description', 'S3 read/write access for IH Agent') `
        -Description "Creating S3 IAM policy: $S3PolicyName"
    Remove-Item $tempS3PolicyFile -Force -ErrorAction SilentlyContinue
    
    Write-Success "S3 IAM policy created successfully"
}

# Attach S3 policy to role
Invoke-AwsCommand -Arguments @('iam', 'attach-role-policy', '--role-name', $RoleName, '--policy-arn', $s3PolicyArn) `
    -Description "Attaching S3 policy to role" -IgnoreErrors

# ============================================================================
# Step 5: Create and Attach Bedrock Policy
# ============================================================================

Write-Host "`n========================================" -ForegroundColor Yellow
Write-Host "Step 5: Creating Bedrock Access Policy" -ForegroundColor Yellow
Write-Host "========================================" -ForegroundColor Yellow

$bedrockPolicyArn = "arn:aws:iam::${AwsAccountId}:policy/$BedrockPolicyName"
$bedrockPolicyExists = Test-ResourceExists -ResourceType "IAM Policy" -Arguments @('iam', 'get-policy', '--policy-arn', $bedrockPolicyArn)

if ($bedrockPolicyExists) {
    Write-Warning "IAM policy '$BedrockPolicyName' already exists. Skipping creation."
}
else {
    $bedrockPolicyDocument = @{
        Version = "2012-10-17"
        Statement = @(
            @{
                Sid = "BedrockInvokeModel"
                Effect = "Allow"
                Action = @(
                    "bedrock:InvokeModel"
                    "bedrock:InvokeModelWithResponseStream"
                )
                Resource = @(
                    "arn:aws:bedrock:${Region}:${AwsAccountId}:inference-profile/us.anthropic.claude-opus-4-7",
                    "arn:aws:bedrock:${Region}:${AwsAccountId}:inference-profile/us.anthropic.claude-sonnet-4-5-20250929-v1:0",
                    "arn:aws:bedrock:${Region}:${AwsAccountId}:foundation-model/anthropic.claude-opus-4-7",
                    "arn:aws:bedrock:${Region}:${AwsAccountId}:foundation-model/anthropic.claude-sonnet-4-5-20250929-v1:0"
                )
            }
        )
    } | ConvertTo-Json -Depth 10
    
    $tempBedrockPolicyFile = Write-TempFile -Content $bedrockPolicyDocument
    Invoke-AwsCommand -Arguments @('iam', 'create-policy', '--policy-name', $BedrockPolicyName, '--policy-document', "file://$tempBedrockPolicyFile", '--description', 'Bedrock access for IH Agent') `
        -Description "Creating Bedrock IAM policy: $BedrockPolicyName"
    Remove-Item $tempBedrockPolicyFile -Force -ErrorAction SilentlyContinue
    
    Write-Success "Bedrock IAM policy created successfully"
}

# Attach Bedrock policy to role
Invoke-AwsCommand -Arguments @('iam', 'attach-role-policy', '--role-name', $RoleName, '--policy-arn', $bedrockPolicyArn) `
    -Description "Attaching Bedrock policy to role" -IgnoreErrors

Write-Success "All policies attached to role successfully"

# ============================================================================
# Summary
# ============================================================================

Write-Host "`n========================================" -ForegroundColor Green
Write-Host "Summary" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Green

$RoleArn = "arn:aws:iam::${AwsAccountId}:role/$RoleName"

Write-Host @"

Resources created/verified for environment: $Environment

  S3 Bucket:        $S3BucketName
  IAM Role:         $RoleName
  Role ARN:         $RoleArn
  S3 Policy:        $S3PolicyName
  Bedrock Policy:   $BedrockPolicyName

EKS Configuration:
  Cluster:          $EksClusterName
  Namespace:        $Namespace
  Service Account:  $ServiceAccountName
  OIDC Provider:    $OidcProviderId

To create the Kubernetes ServiceAccount, apply the following manifest:

---
apiVersion: v1
kind: ServiceAccount
metadata:
  name: $ServiceAccountName
  namespace: $Namespace
  annotations:
    eks.amazonaws.com/role-arn: $RoleArn

To verify the role trust relationship:
  aws iam get-role --role-name $RoleName --query "Role.AssumeRolePolicyDocument"

To list attached policies:
  aws iam list-attached-role-policies --role-name $RoleName

"@

if ($DryRun) {
    Write-Warning "This was a DRY RUN. No resources were actually created."
}
