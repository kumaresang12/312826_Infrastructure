# GitHub Environment Setup Guide

This document provides step-by-step instructions for configuring GitHub repository environments to work with AWS OIDC authentication. Each environment must be properly configured before workflows can authenticate with AWS.

## Table of Contents

1. [Overview](#overview)
2. [Prerequisites](#prerequisites)
3. [Environment Configuration](#environment-configuration)
4. [Required Variables](#required-variables)
5. [Environment-Specific Settings](#environment-specific-settings)
6. [Verification](#verification)
7. [Troubleshooting](#troubleshooting)

---

## Overview

This repository uses AWS OIDC (OpenID Connect) for secure, keyless authentication. Instead of storing AWS access keys as secrets, workflows assume an IAM role using GitHub's OIDC token.

### Benefits of OIDC Authentication

- **No long-term credentials**: Eliminates access key rotation and secret management
- **Automatic expiration**: Temporary credentials with 1-hour default duration
- **Fine-grained control**: Restrict by environment, branch, or workflow
- **Full audit trail**: All role assumptions logged in CloudTrail

### ARN Derivation Pattern

Role ARNs are derived dynamically using an **account-level** role:

```
arn:aws:iam::${AWS_ACCOUNT_ID}:role/github-actions-deploy
```

The role is created **once per AWS account** and can deploy **multiple environments**.
This means only the `AWS_ACCOUNT_ID` needs to be configured per environment.

---

## Prerequisites

Before configuring GitHub environments, ensure:

1. **IAM Bootstrap Complete**: The `github-actions-deploy` role must exist in AWS
   - Run the iam-bootstrap module **once per AWS account**
   - See [IAM Bootstrap Module](../../aws/iam-bootstrap/README.md)
   
   ```bash
   cd aws/iam-bootstrap
   terraform init
   terraform apply -var-file=terraform.tfvars
   ```

2. **Repository Access**: You must have admin access to the GitHub repository

3. **AWS Account Information**: Gather the following for each account:
   - AWS Account ID (12-digit number)
   - AWS Region (e.g., `us-east-1`)
   - Account type (sandbox, engineering, production)

---

## Environment Configuration

### Step 1: Create the GitHub Environment

1. Navigate to repository **Settings** → **Environments**
2. Click **New environment**
3. Enter the environment name (must match Terraform configuration):
   - Examples: `devops01`, `devops03`, `dev01`, `test01`, `prod01`
4. Click **Configure environment**

### Step 2: Configure Environment Protection Rules (Recommended)

For production environments, configure protection rules:

| Setting | Sandbox | Development | Test | Performance | Production |
|---------|---------|-------------|------|-------------|------------|
| Required reviewers | ❌ | ❌ | ✅ (1) | ✅ (1) | ✅ (2) |
| Wait timer (minutes) | 0 | 0 | 0 | 5 | 15 |
| Restrict branches | ❌ | ❌ | ✅ | ✅ | ✅ |

**Recommended branch protection for production:**
- Only allow deployments from: `main`, `release/*`

### Step 3: Add Environment Variables

Add the required variables to each environment (see next section).

---

## Required Variables

Each GitHub environment **must** have the following variables configured:

### Core Variables (Required)

| Variable | Type | Description | Example |
|----------|------|-------------|---------|
| `AWS_ACCOUNT_ID` | Variable | 12-digit AWS Account ID | `787673060237` |
| `AWS_REGION` | Variable | AWS Region for deployments | `us-east-1` |
| `AWS_ACCOUNT_TYPE` | Variable | Account classification | `sandbox`, `engineering`, `production` |
| `ENVIRONMENT_TYPE` | Variable | Environment tier | `sandbox`, `development`, `test`, `performance`, `production` |
| `CLIENT_ID` | Variable | Client/project identifier | `riai` |
| `PRODUCT` | Variable | Product name for tagging | `common`, `tools`, `connectors` |
| `OWNER` | Variable | Team owning the environment | `SRE`, `PE`, `Platform` |

### Optional Variables

| Variable | Type | Description | Example |
|----------|------|-------------|---------|
| `AWS_ROLE_ARN` | Variable | Full role ARN (if not using derivation) | `arn:aws:iam::787673060237:role/github-actions-devops03-deploy` |
| `DOMAIN_NAME` | Variable | Base domain for URL construction | `riai.cloud` |
| `EKS_CLUSTER_NAME` | Variable | Override EKS cluster name | `devops03-riai-eks` |

### Legacy Secrets (To Be Removed)

The following secrets are **deprecated** and should be removed after OIDC migration:

| Secret | Status | Action |
|--------|--------|--------|
| `AWS_ACCESS_KEY_ID` | ⚠️ Deprecated | Remove after OIDC verification |
| `AWS_SECRET_ACCESS_KEY` | ⚠️ Deprecated | Remove after OIDC verification |

---

## Environment-Specific Settings

### Sandbox Environments (devops01, devops03, devops11)

```yaml
AWS_ACCOUNT_ID: "787673060237"
AWS_REGION: "us-east-1"
AWS_ACCOUNT_TYPE: "sandbox"
ENVIRONMENT_TYPE: "sandbox"
CLIENT_ID: "riai"
PRODUCT: "common"
OWNER: "SRE"
```

**IAM Role ARN (derived):**
```
arn:aws:iam::787673060237:role/github-actions-devops0X-deploy
```

### Development Environments (dev01)

```yaml
AWS_ACCOUNT_ID: "952787156724"
AWS_REGION: "us-east-1"
AWS_ACCOUNT_TYPE: "engineering"
ENVIRONMENT_TYPE: "development"
CLIENT_ID: "riai"
PRODUCT: "common"
OWNER: "SRE"
```

**IAM Role ARN (derived):**
```
arn:aws:iam::952787156724:role/github-actions-dev01-deploy
```

### Test Environments (test01)

```yaml
AWS_ACCOUNT_ID: "<test-account-id>"
AWS_REGION: "us-east-1"
AWS_ACCOUNT_TYPE: "engineering"
ENVIRONMENT_TYPE: "test"
CLIENT_ID: "riai"
PRODUCT: "common"
OWNER: "QA"
```

### Performance Environments (perf01)

```yaml
AWS_ACCOUNT_ID: "<perf-account-id>"
AWS_REGION: "us-east-1"
AWS_ACCOUNT_TYPE: "engineering"
ENVIRONMENT_TYPE: "performance"
CLIENT_ID: "riai"
PRODUCT: "common"
OWNER: "PE"
```

### Production Environments (prod01)

```yaml
AWS_ACCOUNT_ID: "<production-account-id>"
AWS_REGION: "us-east-1"
AWS_ACCOUNT_TYPE: "production"
ENVIRONMENT_TYPE: "production"
CLIENT_ID: "riai"
PRODUCT: "common"
OWNER: "SRE"
```

⚠️ **Production environments must have:**
- Required reviewers (minimum 2)
- Deployment branches restricted to `main` only
- Wait timer of 15+ minutes

---

## Verification

### Quick Validation (Recommended)

Use the automated validation workflow to verify your environment configuration:

```bash
# Using GitHub CLI
gh workflow run "Test OIDC Role Assumption" \
  -f environment=devops03 \
  -f test_level=permissions
```

Or run via GitHub UI:
1. Navigate to **Actions** → **Test OIDC Role Assumption**
2. Click **Run workflow**
3. Select environment and test level
4. Review results in the workflow summary

For detailed validation instructions, see: [OIDC Validation Guide](oidc-validation-guide.md)

### Step 1: Verify Environment Variables

Run a test workflow to verify environment configuration:

```yaml
name: Verify Environment Setup
on: workflow_dispatch

jobs:
  verify:
    runs-on: ubuntu-latest
    environment: devops03  # Change to your environment
    permissions:
      id-token: write
      contents: read
    
    steps:
      - name: Display Configuration
        run: |
          echo "Environment: ${{ github.environment }}"
          echo "AWS Account ID: ${{ vars.AWS_ACCOUNT_ID }}"
          echo "AWS Region: ${{ vars.AWS_REGION }}"
          echo "Environment Type: ${{ vars.ENVIRONMENT_TYPE }}"
          
      - name: Verify OIDC Authentication
        uses: aws-actions/configure-aws-credentials@v4
        with:
          role-to-assume: arn:aws:iam::${{ vars.AWS_ACCOUNT_ID }}:role/github-actions-${{ github.environment }}-deploy
          aws-region: ${{ vars.AWS_REGION }}
          
      - name: Verify AWS Access
        run: |
          aws sts get-caller-identity
          echo "✅ OIDC authentication successful!"
```

### Step 2: Verify Role Assumption

Check CloudTrail for successful `AssumeRoleWithWebIdentity` events:

1. Open AWS CloudTrail console
2. Filter by Event name: `AssumeRoleWithWebIdentity`
3. Verify the role ARN matches expected pattern
4. Check the session name includes `GitHubActions`

### Step 3: Test Full Workflow

Run the foundation workflow with `plan` stage to verify end-to-end:

```bash
# Using GitHub CLI
gh workflow run "OT Foundation (EKS, EFS, ALB,...) AWS Deployment" \
  -f environment=devops03 \
  -f stage=plan
```

---

## Troubleshooting

### Error: "Environment 'xxx' does not exist"

**Cause:** The environment hasn't been created in GitHub repository settings.

**Solution:**
1. Navigate to Settings → Environments
2. Create the environment with the exact name used in the workflow

### Error: "Not authorized to perform: sts:AssumeRoleWithWebIdentity"

**Cause:** The IAM role doesn't exist or trust policy is misconfigured.

**Solution:**
1. Verify the role exists: `arn:aws:iam::{account}:role/github-actions-{env}-deploy`
2. Check the role's trust policy allows the repository
3. Verify the environment name in GitHub matches `allowed_environments` in Terraform

### Error: "No OpenIDConnect provider found"

**Cause:** The GitHub OIDC provider hasn't been created in AWS.

**Solution:**
1. Run the foundation Terraform with OIDC enabled
2. Verify the OIDC provider exists in IAM console

### Error: "Variable AWS_ACCOUNT_ID is not defined"

**Cause:** Required environment variable is missing.

**Solution:**
1. Navigate to Settings → Environments → {environment}
2. Add the missing variable under "Environment variables"

### Error: "The role-session-name contains invalid characters"

**Cause:** Session name has special characters or is too long.

**Solution:** The aws-oidc-auth action handles this automatically. If using direct role assumption, ensure session name only contains alphanumeric characters, hyphens, and underscores.

---

## Quick Reference

### Adding a New Environment

1. Create environment in GitHub: Settings → Environments → New
2. Add required variables (copy from similar environment)
3. Run foundation Terraform to create IAM role
4. Test with plan workflow

### Migrating from Access Keys

1. Ensure IAM role exists
2. Add `AWS_ACCOUNT_ID` variable
3. Test OIDC authentication
4. Remove `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` secrets
5. Deactivate old IAM user access keys in AWS

### Environment Checklist

- [ ] Environment created in GitHub repository settings
- [ ] `AWS_ACCOUNT_ID` variable set
- [ ] `AWS_REGION` variable set  
- [ ] `AWS_ACCOUNT_TYPE` variable set
- [ ] `ENVIRONMENT_TYPE` variable set
- [ ] `CLIENT_ID` variable set
- [ ] `PRODUCT` variable set
- [ ] `OWNER` variable set
- [ ] IAM role `github-actions-{env}-deploy` exists in AWS
- [ ] Protection rules configured (for non-sandbox)
- [ ] Test workflow runs successfully

---

## Related Documentation

- [AWS Access Security Model](security-model.md) - Security architecture, monitoring, and best practices
- [AWS ARN Derivation Pattern](aws-arn-derivation.md)
- [OIDC Validation Guide](oidc-validation-guide.md) - Test and validate OIDC configuration
- [GitHub OIDC IAM Role Module](../../aws/foundation/modules/github-oidc/README.md)
- [aws-oidc-auth Composite Action](../actions/aws-oidc-auth/action.yml)
- [Test OIDC Validation Workflow](../workflows/test_oidc_validation.yml) - Automated validation workflow
- [GitHub: Configuring OIDC in AWS](https://docs.github.com/en/actions/deployment/security-hardening-your-deployments/configuring-openid-connect-in-amazon-web-services)
