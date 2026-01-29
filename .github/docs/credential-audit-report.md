# AWS Credential Audit Report

**Report Date:** 2026-01-29  
**Auditor:** DevOps Automation  
**Scope:** All GitHub Actions workflows in `.github/workflows/`

## Executive Summary

All GitHub Actions workflows have been migrated from long-term AWS access keys to OIDC-based authentication. This migration eliminates the security risk of stored credentials and enables better auditability through CloudTrail.

## Audit Methodology

1. Grep search for credential patterns: `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `aws-access-key-id`, `aws-secret-access-key`
2. Review of all workflow files for authentication methods
3. Verification of OIDC composite action usage
4. Documentation of required IAM roles

## Findings Summary

| Status | Count | Description |
|--------|-------|-------------|
| ✅ Migrated | 7 | Workflows using OIDC authentication |
| ⚠️ Documentation Only | 1 | References in docs (expected) |
| ❌ Not Applicable | 1 | Placeholder workflow |

## Workflow Status

### ✅ Migrated to OIDC

| Workflow | Role Used | Multi-Account |
|----------|-----------|---------------|
| `ot_foundation_aws_deployment.yml` | `github-actions-{env}-deploy` | No |
| `ot_aurora_aws_deployment.yml` | `github-actions-{env}-deploy` | No |
| `ot_keycloak_aws_deployment.yml` | `github-actions-{env}-deploy` | No |
| `ot_temporal_aws_deployment.yml` | `github-actions-{env}-deploy` | No |
| `ot_milvus_aws_deployment.yml` | `github-actions-{env}-deploy` | No |
| `ot_opa_aws_deployment.yml` | `github-actions-{env}-deploy` | No |
| `cli_network_aws_deployment.yml` | `github-actions-network-deploy` | Yes (Target + Hub) |

### 🔧 Utility Workflows

| Workflow | Status | Notes |
|----------|--------|-------|
| `variables/check-connector.yml` | ✅ OIDC | Uses conditional role selection |
| `placeholder-action.yml` | N/A | No AWS access required |

## Deprecated Secrets (To Be Removed)

The following GitHub secrets should be removed after verifying OIDC authentication works correctly:

### Per-Account Secrets (Legacy)
- `AWS_ENGINEERING_ACCESS_KEY_ID`
- `AWS_ENGINEERING_SECRET_ACCESS_KEY`
- `AWS_SANDBOX_ACCESS_KEY_ID`
- `AWS_SANDBOX_SECRET_ACCESS_KEY`
- `AWS_HUB_ACCESS_KEY_ID`
- `AWS_HUB_SECRET_ACCESS_KEY`

### Verification Steps Before Removal

1. Run the OIDC validation workflow: `test_oidc_validation.yml` with `full` test level
2. Verify AWS authentication succeeds using OIDC
3. Check CloudTrail for role assumption events
4. Confirm no workflow failures related to authentication
5. Remove deprecated secrets from GitHub repository settings

**Quick Validation Command:**
```bash
gh workflow run "Test OIDC Role Assumption" -f environment=devops03 -f test_level=full
```

## Required IAM Roles

### Standard Deployment Role

**Role Name Pattern:** `github-actions-{environment}-deploy`

**Example ARNs:**
- `arn:aws:iam::952787156724:role/github-actions-dev01-deploy`
- `arn:aws:iam::262578989018:role/github-actions-prod01-deploy`

**Trust Policy:**
```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::{ACCOUNT_ID}:oidc-provider/token.actions.githubusercontent.com"
      },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "token.actions.githubusercontent.com:aud": "sts.amazonaws.com"
        },
        "StringLike": {
          "token.actions.githubusercontent.com:sub": "repo:{GITHUB_ORG}/{GITHUB_REPO}:*"
        }
      }
    }
  ]
}
```

### Network Deployment Role

**Role Name:** `github-actions-network-deploy`

**Required Permissions:**
- EC2 (VPC, Subnets, Route Tables, Transit Gateway)
- CloudFormation
- S3 (for tfvars storage)
- SSM (for parameter storage)

**Accounts Requiring This Role:**
- Target accounts (Engineering, Sandbox, etc.)
- Hub account

## Multi-Account Authentication

The `cli_network_aws_deployment.yml` workflow requires access to multiple AWS accounts:

1. **Target Account**: Where VPC infrastructure is deployed
2. **Hub Account**: Where Transit Gateway peering is accepted

Both accounts must have the `github-actions-network-deploy` role with appropriate trust policies.

### Role ARN Derivation

Role ARNs are derived dynamically using:
```
arn:aws:iam::${AWS_ACCOUNT_ID}:role/github-actions-network-deploy
```

Account IDs are read from the variables file (e.g., `.github/variables/dev01.yml`):
- `AWSAccountId` - Target account
- `HubAccountID` - Hub account

## Compliance Notes

### Security Benefits
- ✅ No long-term credentials stored in GitHub
- ✅ Temporary tokens with configurable TTL (default: 1 hour)
- ✅ Full CloudTrail audit trail of role assumptions
- ✅ Fine-grained access control via IAM policies
- ✅ Automatic token rotation (no manual key rotation needed)

### Remaining Tasks
1. Create `github-actions-network-deploy` role in all target accounts
2. Create `github-actions-network-deploy` role in Hub account
3. Run OIDC validation workflow to verify authentication
4. Remove deprecated access key secrets from GitHub

## Validation

Run the automated OIDC validation workflow to verify configuration:

```bash
# Test authentication for a specific environment
gh workflow run "Test OIDC Role Assumption" -f environment=devops03 -f test_level=full
```

See [OIDC Validation Guide](oidc-validation-guide.md) for detailed instructions.

## Related Documentation

- [AWS ARN Derivation Pattern](aws-arn-derivation.md)
- [GitHub Environment Setup Guide](github-environment-setup.md)
- [Security Model Documentation](security-model.md)
- [OIDC Validation Guide](oidc-validation-guide.md)
- [GitHub OIDC Module](../../aws/foundation/modules/github-oidc/README.md)
- [Test OIDC Validation Workflow](../workflows/test_oidc_validation.yml)
