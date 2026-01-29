# AWS Access Security Model

This document describes the security model for AWS access from GitHub Actions CI/CD pipelines, including the OIDC-based authentication, least privilege permissions, and security best practices.

## Table of Contents

1. [Security Overview](#security-overview)
2. [OIDC Authentication Model](#oidc-authentication-model)
3. [Comparison: OIDC vs Long-term Credentials](#comparison-oidc-vs-long-term-credentials)
4. [Access Control Architecture](#access-control-architecture)
5. [Least Privilege Implementation](#least-privilege-implementation)
6. [Monitoring and Auditing](#monitoring-and-auditing)
7. [Security Best Practices](#security-best-practices)
8. [Incident Response](#incident-response)
9. [Compliance Considerations](#compliance-considerations)

---

## Security Overview

This repository implements a **keyless authentication model** for AWS access using OpenID Connect (OIDC) federation. This approach eliminates the security risks associated with long-term AWS credentials (access keys) and provides enhanced security controls.

### Key Security Features

| Feature | Description |
|---------|-------------|
| **No stored credentials** | No AWS access keys stored as GitHub secrets |
| **Short-lived tokens** | Credentials expire automatically (default: 1 hour) |
| **Identity federation** | GitHub acts as the identity provider |
| **Fine-grained control** | Access restricted by repo, branch, and environment |
| **Complete audit trail** | All access logged in AWS CloudTrail |
| **Automatic rotation** | Each workflow run gets fresh credentials |

---

## OIDC Authentication Model

### How It Works

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                          GitHub Actions Workflow                             │
│                                                                             │
│  1. Workflow starts with 'permissions: id-token: write'                     │
│  2. GitHub generates OIDC token with claims (repo, branch, environment)     │
│  3. Workflow calls AssumeRoleWithWebIdentity with OIDC token                │
└─────────────────────────────────────────────────────────────────────────────┘
                                     │
                                     ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│                              AWS IAM                                         │
│                                                                             │
│  4. IAM validates OIDC token against GitHub's public keys                   │
│  5. IAM checks trust policy conditions (repo, branch, environment)          │
│  6. If valid, IAM issues temporary credentials (STS)                        │
│  7. Credentials returned with limited permissions and expiration            │
└─────────────────────────────────────────────────────────────────────────────┘
                                     │
                                     ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│                          AWS Resources                                       │
│                                                                             │
│  8. Workflow uses temporary credentials to access AWS services              │
│  9. All actions logged in CloudTrail with session identity                  │
│  10. Credentials expire after session duration (max 1 hour for production)  │
└─────────────────────────────────────────────────────────────────────────────┘
```

### OIDC Token Claims

GitHub's OIDC token includes claims that AWS uses for authorization:

| Claim | Description | Example |
|-------|-------------|---------|
| `sub` | Subject (repo + context) | `repo:org/repo:environment:prod01` |
| `aud` | Audience | `sts.amazonaws.com` |
| `iss` | Issuer | `https://token.actions.githubusercontent.com` |
| `repository` | Full repository name | `my-org/my-infrastructure-repo` |
| `repository_owner` | Organization name | `my-org` |
| `ref` | Git reference | `refs/heads/main` |
| `environment` | GitHub environment name | `prod01` |
| `job_workflow_ref` | Workflow file path | `.github/workflows/deploy.yml` |

### Trust Policy Conditions

The IAM role trust policy restricts access using these claims:

```json
{
  "Condition": {
    "StringEquals": {
      "token.actions.githubusercontent.com:aud": "sts.amazonaws.com"
    },
    "StringLike": {
      "token.actions.githubusercontent.com:sub": "repo:my-org/my-repo:environment:prod01"
    }
  }
}
```

---

## Comparison: OIDC vs Long-term Credentials

### Security Risk Comparison

| Risk | Long-term Credentials | OIDC |
|------|----------------------|------|
| **Credential exposure** | High - secrets can leak | ✅ None - no secrets to leak |
| **Credential rotation** | Manual process | ✅ Automatic per-workflow |
| **Blast radius** | Until credentials rotated | ✅ Max 1 hour session |
| **Audit trail** | User-based | ✅ Session-based with workflow context |
| **Least privilege** | Hard to enforce | ✅ Easy per-environment roles |
| **Secret sprawl** | Secrets in multiple places | ✅ No secrets needed |

### Migration Benefits

**Before (Long-term Credentials):**
- ❌ AWS_ACCESS_KEY_ID stored in GitHub Secrets
- ❌ AWS_SECRET_ACCESS_KEY stored in GitHub Secrets
- ❌ Manual key rotation required
- ❌ Keys could be valid for months/years
- ❌ Keys work from anywhere

**After (OIDC):**
- ✅ No secrets stored
- ✅ Automatic credential generation
- ✅ Credentials expire in 1 hour
- ✅ Only valid from specific workflows
- ✅ Complete audit trail in CloudTrail

---

## Access Control Architecture

### Role Naming Convention

Roles follow a consistent naming pattern for easy identification:

```
github-actions-{environment}-deploy
```

Examples:
- `github-actions-devops03-deploy` - Sandbox environment
- `github-actions-dev01-deploy` - Development environment
- `github-actions-prod01-deploy` - Production environment

### ARN Derivation Pattern

Role ARNs are derived dynamically:

```
arn:aws:iam::{AWS_ACCOUNT_ID}:role/github-actions-{environment}-deploy
```

This approach:
- Reduces secret management overhead
- Makes environment configuration simpler
- Enables easy role rotation
- AWS Account IDs are not secrets

### Environment-Specific Controls

| Environment | Branch Restrictions | Reviewers | Session Duration |
|-------------|--------------------| --------- |------------------|
| Sandbox | None | 0 | 3600s (1 hour) |
| Development | None | 0 | 3600s (1 hour) |
| Test | main, develop | 1 | 3600s (1 hour) |
| Performance | main | 1 | 3600s (1 hour) |
| Production | main only | 2 | 3600s (1 hour) |

---

## Least Privilege Implementation

### Permission Categories

The IAM role includes only the permissions needed for each workflow type:

#### 1. Terraform State Access
Required for infrastructure provisioning:
```json
{
  "Effect": "Allow",
  "Action": [
    "s3:GetObject",
    "s3:PutObject",
    "s3:DeleteObject",
    "s3:ListBucket"
  ],
  "Resource": [
    "arn:aws:s3:::terraform-state-bucket",
    "arn:aws:s3:::terraform-state-bucket/*"
  ]
}
```

#### 2. EKS Cluster Access
Required for Kubernetes deployments:
```json
{
  "Effect": "Allow",
  "Action": [
    "eks:DescribeCluster",
    "eks:ListClusters"
  ],
  "Resource": "arn:aws:eks:*:*:cluster/*"
}
```

#### 3. SSM Parameter Store Access
Required for configuration management:
```json
{
  "Effect": "Allow",
  "Action": [
    "ssm:GetParameter",
    "ssm:GetParameters",
    "ssm:GetParametersByPath",
    "ssm:PutParameter"
  ],
  "Resource": "arn:aws:ssm:*:*:parameter/{environment}/*"
}
```

#### 4. ECR Access (Container Workflows)
Required for container image operations:
```json
{
  "Effect": "Allow",
  "Action": [
    "ecr:GetAuthorizationToken",
    "ecr:BatchCheckLayerAvailability",
    "ecr:GetDownloadUrlForLayer",
    "ecr:BatchGetImage",
    "ecr:PutImage",
    "ecr:InitiateLayerUpload",
    "ecr:UploadLayerPart",
    "ecr:CompleteLayerUpload"
  ],
  "Resource": "*"
}
```

### Permission Toggles

Each permission set can be enabled/disabled per role:

| Permission | Default | Use Case |
|------------|---------|----------|
| `enable_terraform_state_access` | true | Infrastructure workflows |
| `enable_eks_access` | true | Kubernetes deployments |
| `enable_ssm_access` | true | Configuration management |
| `enable_ecr_access` | false | Container builds |
| `enable_s3_access` | false | Artifact storage |

---

## Monitoring and Auditing

### CloudTrail Integration

All OIDC role assumptions are logged in CloudTrail:

```json
{
  "eventName": "AssumeRoleWithWebIdentity",
  "userIdentity": {
    "type": "WebIdentityUser",
    "principalId": "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com:my-org/my-repo:environment:prod01",
    "userName": "my-org/my-repo:environment:prod01"
  },
  "requestParameters": {
    "roleArn": "arn:aws:iam::123456789012:role/github-actions-prod01-deploy",
    "roleSessionName": "GitHubActions-12345678"
  }
}
```

### Session Naming Convention

Session names include the GitHub run ID for traceability:
```
GitHubActions-{run_id}
```

This enables:
- Correlation between GitHub workflow runs and AWS actions
- Investigation of specific deployments
- Audit compliance requirements

### Recommended CloudWatch Alarms

Configure alerts for:

| Alert | Condition | Priority |
|-------|-----------|----------|
| Failed role assumptions | EventName=AssumeRoleWithWebIdentity AND errorCode EXISTS | High |
| Role assumption from unexpected repo | Subject not matching known repos | Critical |
| Unusual activity patterns | Spike in API calls from OIDC role | Medium |

### Example CloudWatch Insights Query

```sql
fields @timestamp, userIdentity.userName, requestParameters.roleArn, errorCode
| filter eventName = 'AssumeRoleWithWebIdentity'
| sort @timestamp desc
| limit 100
```

---

## Security Best Practices

### ✅ Do's

1. **Use environment-specific roles**
   - One role per environment for isolation
   - Separate permissions per environment

2. **Restrict by branch for production**
   - Only allow `main` branch for production
   - Use `allowed_branches = ["main"]` in configuration

3. **Enable GitHub environment protection**
   - Require reviewers for production
   - Configure deployment branch restrictions

4. **Keep session duration short**
   - Use 1-hour max session for production
   - Don't extend sessions unnecessarily

5. **Monitor CloudTrail events**
   - Set up alerts for failed authentications
   - Review access patterns regularly

6. **Use least privilege permissions**
   - Enable only required permission sets
   - Review and audit permissions quarterly

### ❌ Don'ts

1. **Don't create wildcard trust policies**
   ```json
   // BAD - allows any repo
   "sub": "repo:my-org/*:*"
   ```

2. **Don't share roles across environments**
   - Each environment should have its own role

3. **Don't extend session duration beyond 1 hour for production**
   - Longer sessions increase blast radius

4. **Don't grant admin permissions**
   - Use specific, minimal permissions

5. **Don't bypass environment protection rules**
   - They exist for security reasons

---

## Incident Response

### Suspected Credential Compromise

If you suspect a workflow's access has been compromised:

1. **Immediate Actions (within 15 minutes)**
   - Disable the IAM role in AWS Console
   - Review active sessions in CloudTrail
   - Check recent API calls from the role

2. **Investigation (within 1 hour)**
   - Identify the scope of access
   - Review GitHub Actions workflow runs
   - Check for unauthorized code changes

3. **Recovery (within 4 hours)**
   - Create a new IAM role with updated trust policy
   - Update the OIDC thumbprint if GitHub's certificate changed
   - Re-enable workflows with new role

4. **Post-Incident (within 24 hours)**
   - Document timeline and impact
   - Update security monitoring
   - Conduct lessons learned session

### Role Suspension

To immediately suspend an OIDC role:

```bash
# Via AWS CLI
aws iam update-assume-role-policy \
  --role-name github-actions-prod01-deploy \
  --policy-document '{
    "Version": "2012-10-17",
    "Statement": [{
      "Effect": "Deny",
      "Principal": "*",
      "Action": "sts:AssumeRoleWithWebIdentity"
    }]
  }'
```

### Contact Information

| Situation | Contact | Response Time |
|-----------|---------|---------------|
| Security incident | Security Team | < 15 minutes |
| Role access issues | SRE Team | < 1 hour |
| Permission requests | Platform Team | < 4 hours |

---

## Compliance Considerations

### SOC 2 Type II

OIDC authentication supports SOC 2 requirements:

| Control | OIDC Implementation |
|---------|---------------------|
| CC6.1 - Logical Access Security | Role-based access with environment isolation |
| CC6.2 - Access Authorization | Trust policy conditions restrict access |
| CC6.3 - Access Removal | Automatic credential expiration |
| CC7.1 - Configuration Management | Infrastructure as Code with audit trail |

### CIS AWS Foundations Benchmark

| Recommendation | Status |
|----------------|--------|
| 1.4 - Avoid use of root account | ✅ N/A - using federated identity |
| 1.5 - MFA for root | ✅ N/A - no human access |
| 1.10 - No access keys for root | ✅ Compliant - no access keys used |
| 1.11 - Rotate access keys | ✅ Compliant - no long-term credentials |
| 1.12 - Remove unused credentials | ✅ Compliant - credentials are ephemeral |

---

## Related Documentation

- [GitHub Environment Setup Guide](github-environment-setup.md) - Configure GitHub environments
- [AWS ARN Derivation Pattern](aws-arn-derivation.md) - How role ARNs are derived
- [OIDC Validation Guide](oidc-validation-guide.md) - Test and validate OIDC configuration
- [Credential Audit Report](credential-audit-report.md) - Audit of all workflow credential usage
- [GitHub OIDC IAM Role Module](../../aws/foundation/modules/github-oidc/README.md) - Terraform module documentation
- [aws-oidc-auth Composite Action](../actions/aws-oidc-auth/action.yml) - Composite action for authentication
- [Test OIDC Validation Workflow](../workflows/test_oidc_validation.yml) - Automated validation workflow

---

## Revision History

| Date | Version | Description |
|------|---------|-------------|
| 2026-01-29 | 1.0 | Initial security documentation for OIDC access model |
| 2026-01-29 | 1.1 | Added validation workflow and guide references |
