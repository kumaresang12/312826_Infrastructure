# AWS Role ARN Derivation Pattern

This document describes the ARN derivation pattern used for GitHub Actions OIDC authentication.

## Overview

Instead of storing complete IAM role ARNs as secrets, we derive them dynamically using:

```
arn:aws:iam::${AWS_ACCOUNT_ID}:role/${ROLE_NAME}
```

This approach:
- Reduces secret management overhead
- Makes environment configuration simpler
- Follows the principle of least knowledge
- Enables easy role rotation without updating secrets

## ARN Derivation Formula

```
Role ARN = arn:{partition}:iam::{account_id}:role/{role_name}

Where:
  - partition: aws (or aws-cn, aws-us-gov for other partitions)
  - account_id: AWS Account ID (12 digits)
  - role_name: IAM role name following naming convention
```

## Naming Convention

Role names follow the pattern:

```
github-actions-{environment}-deploy
```

Examples:
- `github-actions-devops03-deploy`
- `github-actions-prod01-deploy`
- `github-actions-dev01-deploy`

## Environment Configuration

Each GitHub environment should have:

| Variable | Description | Example |
|----------|-------------|---------|
| `AWS_ACCOUNT_ID` | AWS Account ID | `787673060237` |
| `AWS_REGION` | AWS Region | `us-east-1` |
| `AWS_ACCOUNT_TYPE` | Account type (sandbox/engineering) | `sandbox` |

## Using the ARN Derivation in Workflows

### Option 1: Using the aws-oidc-auth Composite Action

```yaml
jobs:
  deploy:
    runs-on: ubuntu-latest
    environment: devops03
    permissions:
      id-token: write  # Required for OIDC
      contents: read

    steps:
      - uses: actions/checkout@v4

      - name: Configure AWS Credentials
        uses: ./.github/actions/aws-oidc-auth
        with:
          aws-account-id: ${{ vars.AWS_ACCOUNT_ID }}
          aws-region: ${{ vars.AWS_REGION }}
          environment: ${{ inputs.environment }}
```

### Option 2: Direct ARN Derivation

```yaml
jobs:
  deploy:
    runs-on: ubuntu-latest
    environment: devops03
    permissions:
      id-token: write
      contents: read

    env:
      ROLE_NAME: github-actions-${{ inputs.environment }}-deploy

    steps:
      - name: Configure AWS Credentials
        uses: aws-actions/configure-aws-credentials@v4
        with:
          role-to-assume: arn:aws:iam::${{ vars.AWS_ACCOUNT_ID }}:role/${{ env.ROLE_NAME }}
          role-session-name: GitHubActions-${{ github.run_id }}
          aws-region: ${{ vars.AWS_REGION }}
```

### Option 3: Environment-Specific Role ARN Variable

For flexibility, you can also store the complete role ARN as an environment variable:

```yaml
# In GitHub environment settings:
# AWS_ROLE_ARN = arn:aws:iam::787673060237:role/github-actions-devops03-deploy

steps:
  - name: Configure AWS Credentials
    uses: aws-actions/configure-aws-credentials@v4
    with:
      role-to-assume: ${{ vars.AWS_ROLE_ARN }}
      aws-region: ${{ vars.AWS_REGION }}
```

## Terraform Module Usage

The `github-oidc` module outputs all necessary values for ARN derivation:

```hcl
module "github_oidc" {
  source = "./modules/github-oidc"

  role_name   = "github-actions-${var.environment_name}-deploy"
  github_org  = "my-organization"
  github_repo = "my-infrastructure-repo"

  allowed_environments = [var.environment_name]
  # ... other configuration
}

# Outputs available:
# - module.github_oidc.role_arn           (complete ARN)
# - module.github_oidc.role_name          (role name only)
# - module.github_oidc.aws_account_id     (for derivation)
# - module.github_oidc.role_arn_pattern   (derived ARN)
# - module.github_oidc.github_actions_config (complete config)
```

## Security Considerations

1. **Account ID is not sensitive**: AWS Account IDs are not secrets and can be safely stored as environment variables

2. **Role name convention**: Using a consistent naming convention makes it easy to derive ARNs and maintain security

3. **Trust policy**: The IAM role's trust policy restricts who can assume the role based on:
   - GitHub organization/repository
   - Branch name
   - Environment name

4. **Session naming**: Use descriptive session names for CloudTrail auditing

## Migration Guide

### From Access Keys to OIDC

1. **Before (using access keys)**:
   ```yaml
   - uses: aws-actions/configure-aws-credentials@v4
     with:
       aws-access-key-id: ${{ secrets.AWS_ACCESS_KEY_ID }}
       aws-secret-access-key: ${{ secrets.AWS_SECRET_ACCESS_KEY }}
       aws-region: us-east-1
   ```

2. **After (using OIDC with ARN derivation)**:
   ```yaml
   - uses: ./.github/actions/aws-oidc-auth
     with:
       aws-account-id: ${{ vars.AWS_ACCOUNT_ID }}
       aws-region: ${{ vars.AWS_REGION }}
       environment: ${{ inputs.environment }}
   ```

### Checklist

- [ ] Deploy GitHub OIDC IAM role using Terraform module
- [ ] Add `AWS_ACCOUNT_ID` to GitHub environment variables
- [ ] Update workflow to use OIDC authentication
- [ ] Add `permissions: id-token: write` to workflow
- [ ] Test in non-production environment
- [ ] Remove old AWS access key secrets
- [ ] Deactivate and delete old IAM user access keys

---

## Related Documentation

- **[AWS Access Security Model](security-model.md)** - Security architecture, monitoring, and best practices
- **[GitHub Environment Setup Guide](github-environment-setup.md)** - Complete guide for configuring GitHub repository environments
- [GitHub OIDC IAM Role Module](../../aws/foundation/modules/github-oidc/README.md) - Terraform module documentation
- [aws-oidc-auth Composite Action](../actions/aws-oidc-auth/action.yml) - Composite action for AWS authentication
