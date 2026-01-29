# OIDC Role Assumption Validation Guide

This document provides comprehensive instructions for validating that OIDC-based AWS authentication is working correctly across all environments.

## Table of Contents

1. [Overview](#overview)
2. [Quick Validation (Automated)](#quick-validation-automated)
3. [Manual Validation Steps](#manual-validation-steps)
4. [Troubleshooting](#troubleshooting)
5. [Validation Checklist](#validation-checklist)

---

## Overview

The OIDC authentication system replaces long-term AWS access keys with temporary credentials obtained via GitHub's OIDC federation. This guide helps you verify that:

1. **GitHub Environment** is correctly configured with required variables
2. **IAM Role** is created and has the correct trust policy
3. **Permissions** are sufficient for deployment operations
4. **End-to-end** workflows can successfully access AWS resources

### Related Documentation

- [Security Model](.github/docs/security-model.md) - OIDC architecture and security details
- [GitHub Environment Setup](.github/docs/github-environment-setup.md) - Configure GitHub environments
- [AWS ARN Derivation](.github/docs/aws-arn-derivation.md) - Role ARN patterns
- [GitHub OIDC Module](aws/foundation/modules/github-oidc/README.md) - Terraform module documentation

---

## Quick Validation (Automated)

The easiest way to validate OIDC configuration is using the automated test workflow.

### Running the Test Workflow

1. **Navigate to Actions**:
   ```
   https://github.com/{org}/{repo}/actions/workflows/test_oidc_validation.yml
   ```

2. **Click "Run workflow"**

3. **Select options**:
   - **Environment**: The environment to test (e.g., `devops03`, `prod01`)
   - **Test Level**:
     - `basic` - Only tests authentication
     - `permissions` - Tests authentication + IAM permissions
     - `full` - Tests authentication + permissions + service connectivity

4. **Review results** in the workflow run summary

### Test Levels Explained

| Level | What It Tests | Duration |
|-------|---------------|----------|
| `basic` | OIDC token exchange, role assumption | ~30s |
| `permissions` | + S3, SSM, EKS, ECR access | ~1m |
| `full` | + EKS connectivity, SSM parameter reading | ~2m |

### Expected Output

A successful test will show:

```
╔═══════════════════════════════════════════════════════════════╗
║          OIDC ROLE ASSUMPTION VALIDATION REPORT               ║
╠═══════════════════════════════════════════════════════════════╣
║  ✅ Environment Configuration: PASS                          ║
║  ✅ OIDC Authentication: PASS                                ║
║  ✅ IAM Permissions: PASS                                    ║
║  ✅ Service Access: PASS                                     ║
╚═══════════════════════════════════════════════════════════════╝
```

---

## Manual Validation Steps

If automated testing fails or you need to debug, follow these manual steps.

### Step 1: Verify GitHub Environment Configuration

1. **Go to repository settings**:
   ```
   https://github.com/{org}/{repo}/settings/environments/{environment}
   ```

2. **Check required variables exist**:

   | Variable | Description | Example |
   |----------|-------------|---------|
   | `AWS_ACCOUNT_ID` | 12-digit AWS account ID | `123456789012` |
   | `AWS_REGION` | AWS region | `us-east-1` |
   | `AWS_ACCOUNT_TYPE` | Account classification | `sandbox` or `engineering` |
   | `ENVIRONMENT_TYPE` | Environment tier | `development`, `production` |
   | `CLIENT_ID` | Client identifier | `riai` |

3. **Verify values are not empty** (GitHub shows variable names but not values for security)

### Step 2: Verify IAM Role Exists

Using AWS CLI with appropriate credentials:

```bash
# Set the target account
ACCOUNT_ID="123456789012"
ENVIRONMENT="devops03"
ROLE_NAME="github-actions-${ENVIRONMENT}-deploy"

# Check if role exists
aws iam get-role --role-name "$ROLE_NAME" --query 'Role.RoleName' --output text

# Expected output: github-actions-devops03-deploy
```

### Step 3: Verify Trust Policy

```bash
# Get the trust policy
aws iam get-role --role-name "$ROLE_NAME" --query 'Role.AssumeRolePolicyDocument' --output json
```

The trust policy should include:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com"
      },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "token.actions.githubusercontent.com:aud": "sts.amazonaws.com"
        },
        "StringLike": {
          "token.actions.githubusercontent.com:sub": "repo:your-org/your-repo:environment:devops03"
        }
      }
    }
  ]
}
```

### Step 4: Verify OIDC Provider Exists

```bash
# List OIDC providers in the account
aws iam list-open-id-connect-providers

# Get provider details
aws iam get-open-id-connect-provider \
  --open-id-connect-provider-arn "arn:aws:iam::${ACCOUNT_ID}:oidc-provider/token.actions.githubusercontent.com"
```

The provider should have:
- **Thumbprint**: GitHub's OIDC signing certificate thumbprint
- **ClientIDList**: Should include `sts.amazonaws.com`

### Step 5: Test Role Assumption (In Workflow)

Add a debug step to any workflow:

```yaml
- name: Debug OIDC Authentication
  run: |
    echo "::group::AWS Identity"
    aws sts get-caller-identity --output json
    echo "::endgroup::"
    
    echo "::group::Role Details"
    ROLE_ARN=$(aws sts get-caller-identity --query 'Arn' --output text)
    echo "Assumed Role ARN: $ROLE_ARN"
    echo "::endgroup::"
```

---

## Troubleshooting

### Common Issues

#### 1. "Could not assume role"

**Symptoms**:
```
Error: Could not assume role with OIDC: Not authorized to perform sts:AssumeRoleWithWebIdentity
```

**Causes & Solutions**:

| Cause | Solution |
|-------|----------|
| Role doesn't exist | Run foundation terraform to create the role |
| Wrong environment name | Verify environment matches trust policy condition |
| Wrong repository | Update trust policy to include correct repo |
| Missing OIDC provider | Run foundation terraform to create provider |

**Debug Steps**:
```bash
# Check CloudTrail for the failed AssumeRoleWithWebIdentity call
aws cloudtrail lookup-events \
  --lookup-attributes AttributeKey=EventName,AttributeValue=AssumeRoleWithWebIdentity \
  --start-time $(date -u -d '1 hour ago' +%Y-%m-%dT%H:%M:%SZ) \
  --query 'Events[*].CloudTrailEvent' --output text | jq .
```

#### 2. "Missing environment variable: AWS_ACCOUNT_ID"

**Cause**: GitHub environment not configured or variable missing.

**Solution**:
1. Go to repository Settings > Environments
2. Select or create the environment
3. Add `AWS_ACCOUNT_ID` as an environment variable

#### 3. "Access Denied" After Authentication

**Symptoms**: Role assumption succeeds but API calls fail.

**Cause**: Role lacks required IAM permissions.

**Solution**: Update the role's permission policies. Check:
- Terraform state bucket access
- SSM Parameter Store permissions
- EKS cluster permissions

```bash
# List attached policies
aws iam list-attached-role-policies --role-name "$ROLE_NAME"

# Get inline policies
aws iam list-role-policies --role-name "$ROLE_NAME"
```

#### 4. "SubjectConfirmation" Error

**Symptoms**:
```
Error: An error occurred (InvalidIdentityToken) when calling the AssumeRoleWithWebIdentity operation
```

**Causes**:
- Thumbprint mismatch
- Clock skew between GitHub and AWS

**Solution**:
```bash
# Verify thumbprint matches current GitHub certificate
# GitHub's OIDC thumbprint can be obtained from:
# https://token.actions.githubusercontent.com/.well-known/openid-configuration
```

### Debug Checklist

Use this checklist when debugging OIDC issues:

```
□ GitHub environment exists in repository settings
□ AWS_ACCOUNT_ID variable is set (not secret, must be variable)
□ AWS_REGION variable is set
□ IAM role exists in the AWS account
□ OIDC provider exists in the AWS account
□ Trust policy references correct repository and environment
□ Role has required permissions attached
□ Workflow has 'id-token: write' permission
□ aws-oidc-auth action is called before AWS operations
```

---

## Validation Checklist

### Pre-Deployment Validation

Before running deployment workflows, verify:

| # | Check | Command/Action | Expected Result |
|---|-------|----------------|-----------------|
| 1 | GitHub environment exists | Check repo settings | Environment visible |
| 2 | Variables configured | Check environment variables | All required vars present |
| 3 | Run test workflow | Trigger `test_oidc_validation.yml` | All tests pass |
| 4 | Check CloudTrail | AWS Console > CloudTrail | AssumeRoleWithWebIdentity events |

### Post-Deployment Validation

After running the foundation workflow:

| # | Check | Command/Action | Expected Result |
|---|-------|----------------|-----------------|
| 1 | OIDC provider created | `aws iam list-open-id-connect-providers` | Provider listed |
| 2 | IAM role created | `aws iam get-role --role-name github-actions-{env}-deploy` | Role details returned |
| 3 | Role ARN in SSM | `aws ssm get-parameter --name /{env}/riai/foundation/github_oidc_role_arn` | ARN value |
| 4 | Full test passes | Run test workflow with `full` level | All tests pass |

### Environment Matrix

Track validation status across all environments:

| Environment | OIDC Provider | IAM Role | Basic Test | Full Test | Last Validated |
|-------------|---------------|----------|------------|-----------|----------------|
| devops01    | ⬜            | ⬜       | ⬜         | ⬜        | -              |
| devops03    | ⬜            | ⬜       | ⬜         | ⬜        | -              |
| dev01       | ⬜            | ⬜       | ⬜         | ⬜        | -              |
| test01      | ⬜            | ⬜       | ⬜         | ⬜        | -              |
| prod01      | ⬜            | ⬜       | ⬜         | ⬜        | -              |

---

## Success Criteria

OIDC validation is complete when:

1. ✅ Test workflow passes for the target environment
2. ✅ CloudTrail shows successful `AssumeRoleWithWebIdentity` events
3. ✅ Deployment workflow can authenticate and access AWS resources
4. ✅ No long-term credentials (access keys) are used in any workflow

## Next Steps

After successful validation:

1. **Remove any remaining access keys** from GitHub secrets
2. **Document the validated configuration** in the environment matrix above
3. **Set up CloudWatch alarms** for failed role assumption attempts
4. **Schedule periodic validation** (recommend: weekly) using the test workflow
