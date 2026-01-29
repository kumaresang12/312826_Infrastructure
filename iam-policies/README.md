# IAM Policies Reference

This directory contains reference IAM policies used for GitHub Actions OIDC-based access to AWS resources.

## Overview

The RIAI infrastructure uses **OIDC-based authentication** instead of long-term AWS access keys. All policies are deployed via Terraform in the [github-oidc module](../aws/foundation/modules/github-oidc/).

## Policy Structure

| File | Description | Applied By |
|------|-------------|------------|
| [github-actions-deploy.json](github-actions-deploy.json) | Main deployment role policy for GitHub Actions | github-oidc module |
| [terraform-state-access.json](terraform-state-access.json) | S3/DynamoDB access for Terraform state | github-oidc module |
| [eks-access.json](eks-access.json) | EKS cluster access for Kubernetes deployments | github-oidc module |
| [ssm-access.json](ssm-access.json) | SSM Parameter Store access for configuration | github-oidc module |
| [ecr-access.json](ecr-access.json) | ECR access for container image operations | github-oidc module |
| [s3-access.json](s3-access.json) | S3 bucket access for artifacts/backups | github-oidc module |

## Role Naming Convention

Roles follow the pattern: `github-actions-{environment}-deploy`

Examples:
- `github-actions-devops03-deploy` (Sandbox)
- `github-actions-dev01-deploy` (Development)
- `github-actions-prod01-deploy` (Production)

## Trust Policy

All roles use the same trust policy structure to allow GitHub Actions to assume the role via OIDC:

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
          "token.actions.githubusercontent.com:sub": "repo:{GITHUB_ORG}/{GITHUB_REPO}:environment:{ENVIRONMENT}"
        }
      }
    }
  ]
}
```

## Least Privilege Principle

Each policy is designed with least-privilege access:

1. **Terraform State Access** - Only the specific S3 bucket and DynamoDB table for state
2. **EKS Access** - Read cluster info + update config for deployments
3. **SSM Access** - Scoped to `/{environment}/*` prefix
4. **ECR Access** - Container registry operations only
5. **S3 Access** - Limited to specific buckets per environment

## AWS Resources Accessed

| Service | Resource Type | Operations |
|---------|--------------|------------|
| S3 | Terraform state bucket | Read/Write/Delete objects |
| DynamoDB | State lock table | Read/Write lock items |
| EKS | Cluster | Describe, List, UpdateConfig, AccessKubernetesApi |
| SSM | Parameters | Get, Put, Delete, List |
| ECR | Repositories | Push/Pull images |
| IAM | Roles | PassRole (for service accounts) |

## Audit Trail

All role assumptions are logged in AWS CloudTrail with the event name `AssumeRoleWithWebIdentity`. Session names include the GitHub Actions run ID for traceability.

See [Security Model Documentation](../.github/docs/security-model.md) for complete security details.

## Related Documentation

- [Credential Audit Report](../.github/docs/credential-audit-report.md)
- [Security Model](../.github/docs/security-model.md)
- [OIDC Validation Guide](../.github/docs/oidc-validation-guide.md)
- [GitHub Environment Setup](../.github/docs/github-environment-setup.md)

## Deprecated Policies

The following files are kept for historical reference only:

- `engineering-policy.yml` - Legacy example policy (deprecated)
- `sandbox-policy.yml` - Legacy example policy (deprecated)

⚠️ **These legacy policies are NOT used in production.** All active policies are managed via Terraform.
