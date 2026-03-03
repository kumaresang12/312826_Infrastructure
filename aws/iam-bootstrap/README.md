# IAM Bootstrap Module

This standalone module creates the GitHub Actions OIDC authentication infrastructure required before deploying any other resources. It solves the "chicken-and-egg" problem where OIDC authentication is needed to deploy infrastructure, but the OIDC role itself is part of the infrastructure.

## Key Design Principles

1. **Account-Type Based Configuration**: Branch and environment restrictions are automatically determined by the `account_type`, following the CI/CD strategy.

2. **Simplified Repository Configuration**: Just specify your container repo (infrastructure) and a list of application repos - all get the same permissions.

3. **One-Time Manual Setup**: Run this module once per AWS account using temporary CLI credentials.

4. **Zero Infrastructure Dependencies**: No dependencies on VPC, EKS, or any other resources.

## Account Type to Branch/Environment Mapping

The module automatically configures trust policy based on `account_type`:

| Account Type  | Branches Allowed         | Environments            | Use Case |
|---------------|--------------------------|-------------------------|----------|
| `production`  | `main` only              | `prod01`                | Production deployments |
| `staging`     | `main`, `release/*`      | `uat`, `demo`, `performance` | Pre-production testing |
| `engineering` | `main`, `release/*`, `dev` | `dev01`, `test`        | Development & integration |
| `sandbox`     | All branches (`*`)       | `devops*`               | Experimentation |

> **Note**: All tags (`refs/tags/v*`) are allowed in all account types to support release workflows.

### Trust Policy Enforcement

**Important Security Design**: To enforce branch restrictions at the IAM layer:

- **Sandbox accounts**: Trust policy includes both branch-based AND environment-based subjects. Since all branches are allowed anyway, workflows can use `environment: devopsXX` freely.

- **All other accounts** (production, staging, engineering): Trust policy includes **only branch-based subjects**. This ensures that even if a workflow specifies `environment: prod01`, it cannot assume the role unless it's running from an allowed branch (e.g., `main`).

This design prevents a security bypass where a workflow on a feature branch could use `environment: prod01` to assume the production role. GitHub Environment protection rules provide an additional layer of control but are not relied upon as the sole enforcement mechanism.

## Architecture

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                       AWS Account (Sandbox - all branches allowed)          │
│                                                                             │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │              IAM Role: github-actions-deploy                         │   │
│  │                                                                      │   │
│  │  Trust Policy (sandbox):                                             │   │
│  │  ✓ repo:my-org/312826_Infrastructure:ref:refs/heads/*               │   │
│  │  ✓ repo:my-org/312826_Infrastructure:environment:devops*  ← included│   │
│  │  ✓ repo:my-org/312826_Infrastructure:ref:refs/tags/v*               │   │
│  │                                                                      │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────────────────────┐
│                       AWS Account (Production - main only)                  │
│                                                                             │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │              IAM Role: github-actions-deploy                         │   │
│  │                                                                      │   │
│  │  Trust Policy (production):                                          │   │
│  │  ✓ repo:my-org/312826_Infrastructure:ref:refs/heads/main            │   │
│  │  ✗ environment:prod01 NOT included (enforces branch restriction)    │   │
│  │  ✓ repo:my-org/312826_Infrastructure:ref:refs/tags/v*               │   │
│  │                                                                      │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────────────────┘
```

## Quick Start

There are two ways to run the IAM bootstrap:
1. **GitHub Actions Pipeline** (Recommended) - Uses pre-configured repository secrets
2. **Manual CLI** - Uses local AWS credentials

---

### Option A: GitHub Actions Pipeline (Recommended)

The repository includes a workflow that automates the bootstrap process using pre-configured access keys stored as repository secrets.

#### Prerequisites

Repository secrets must be configured:
- `AWS_SANDBOX_ACCESS_KEY_ID` / `AWS_SANDBOX_SECRET_ACCESS_KEY`
- `AWS_ENGINEERING_ACCESS_KEY_ID` / `AWS_ENGINEERING_SECRET_ACCESS_KEY`
- `AWS_STAGING_ACCESS_KEY_ID` / `AWS_STAGING_SECRET_ACCESS_KEY`
- `AWS_PRODUCTION_ACCESS_KEY_ID` / `AWS_PRODUCTION_SECRET_ACCESS_KEY`

#### Step 1: Run the Pipeline

1. Go to **Actions** → **OT IAM Bootstrap**
2. Click **Run workflow**
3. Select the target account: `SANDBOX`, `ENGINEERING`, `STAGING`, or `PRODUCTION`
4. Select stage: `plan` (review first) or `apply`
5. Click **Run workflow**

```bash
# Or use GitHub CLI
gh workflow run ot_iam_bootstrap.yml -f account=SANDBOX -f stage=plan

# After reviewing the plan, apply
gh workflow run ot_iam_bootstrap.yml -f account=SANDBOX -f stage=apply
```

#### Step 2: Verify in Workflow Output

The workflow will display the role ARN, allowed branches, and environments upon successful completion.

---

### Option B: Manual CLI Execution

#### Prerequisites

1. AWS CLI configured with administrative credentials (temporary, for bootstrap only)
2. OpenTofu installed
3. Access to the target AWS account

#### Step 1: Configure Variables

Create a `terraform.tfvars` file:

```hcl
# Account type determines branch/environment restrictions automatically
account_type = "sandbox"  # or "engineering", "staging", "production"

# GitHub repository configuration
github_org     = "your-organization"
container_repo = "312826_Infrastructure"  # Infrastructure repo

# Application repos get the same permissions as the container repo
application_repos = [
  "312826_Reinvention.AI",
  "312826_Canvas",
  "312826_architecture-security-poc",
]

# Terraform state bucket(s) in this account
terraform_state_buckets = ["your-terraform-state-bucket"]

# Tags
tags = {
  Project   = "RIAI"
  ManagedBy = "OpenTofu"
}
```

#### Step 2: Initialize and Apply

```bash
# Navigate to the bootstrap module
cd aws/iam-bootstrap

# Initialize OpenTofu
tofu init

# Review the plan
tofu plan -var-file=terraform.tfvars

# Apply (creates the OIDC provider and IAM role)
tofu apply -var-file=terraform.tfvars
```

---

### Post-Bootstrap: Configure GitHub Repository

After applying (via pipeline or CLI), configure each GitHub environment with:

| Variable | Description | Example |
|----------|-------------|---------|
| `AWS_ACCOUNT_ID` | AWS Account ID | `123456789012` |
| `AWS_REGION` | AWS Region | `us-east-1` |
| `AWS_ROLE_NAME` | IAM Role Name | `github-actions-deploy` |

The `aws-oidc-auth` action will automatically derive the role ARN:
```
arn:aws:iam::${AWS_ACCOUNT_ID}:role/${AWS_ROLE_NAME}
```

## Usage Examples

### Sandbox Account

```hcl
account_type   = "sandbox"
github_org     = "my-org"
container_repo = "312826_Infrastructure"

application_repos = [
  "312826_Reinvention.AI",
  "312826_Canvas",
]

terraform_state_buckets = ["s3-sandbox-terraform-state"]

tags = {
  Project     = "RIAI"
  Environment = "sandbox"
}

# Result: All branches allowed, deploys to devops* environments
```

### Engineering Account

```hcl
account_type   = "engineering"
github_org     = "my-org"
container_repo = "312826_Infrastructure"

application_repos = [
  "312826_Reinvention.AI",
  "312826_Canvas",
]

terraform_state_buckets = ["s3-engineering-terraform-state"]

tags = {
  Project     = "RIAI"
  Environment = "engineering"
}

# Result: main, release/*, dev branches allowed, deploys to dev01, test
```

### Production Account

```hcl
account_type   = "production"
github_org     = "my-org"
container_repo = "312826_Infrastructure"

application_repos = [
  "312826_Reinvention.AI",
  "312826_Canvas",
]

terraform_state_buckets = ["s3-production-terraform-state"]

tags = {
  Project     = "RIAI"
  Environment = "production"
}

# Result: main branch only, deploys to prod01 environment
```

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `account_type` | Account type: `production`, `staging`, `engineering`, `sandbox` | `string` | n/a | **yes** |
| `github_org` | GitHub organization name | `string` | n/a | **yes** |
| `container_repo` | Infrastructure repository name | `string` | n/a | **yes** |
| `application_repos` | List of application repositories | `list(string)` | `[]` | no |
| `role_name` | Name of the IAM role | `string` | `"github-actions-deploy"` | no |
| `create_oidc_provider` | Create the OIDC provider | `bool` | `true` | no |
| `max_session_duration` | Max session duration (seconds) | `number` | `3600` | no |
| `terraform_state_buckets` | S3 buckets for Terraform state | `list(string)` | `[]` | no |
| `terraform_state_dynamodb_tables` | DynamoDB tables for state locking | `list(string)` | `[]` | no |
| `ssm_parameter_prefixes` | SSM parameter path prefixes | `list(string)` | `[]` | no |
| `enable_eks_access` | Enable EKS permissions | `bool` | `true` | no |
| `enable_ssm_access` | Enable SSM permissions | `bool` | `true` | no |
| `enable_ecr_access` | Enable ECR permissions | `bool` | `true` | no |
| `enable_iam_access` | Enable IAM permissions | `bool` | `true` | no |
| `enable_vpc_access` | Enable VPC permissions | `bool` | `true` | no |
| `enable_rds_access` | Enable RDS/Aurora permissions | `bool` | `true` | no |
| `enable_efs_access` | Enable EFS permissions | `bool` | `true` | no |
| `enable_secrets_manager_access` | Enable Secrets Manager | `bool` | `true` | no |
| `enable_kms_access` | Enable KMS permissions | `bool` | `true` | no |
| `enable_cloudwatch_logs_access` | Enable CloudWatch Logs | `bool` | `true` | no |
| `enable_route53_access` | Enable Route 53 | `bool` | `true` | no |
| `enable_acm_access` | Enable ACM | `bool` | `true` | no |
| `enable_elb_access` | Enable ELB | `bool` | `true` | no |
| `enable_autoscaling_access` | Enable Auto Scaling | `bool` | `true` | no |
| `enable_ec2_launch_template_access` | Enable EC2 Launch Templates | `bool` | `true` | no |
| `enable_network_access` | Enable network infrastructure | `bool` | `true` | no |
| `tags` | Tags for all resources | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `role_arn` | Full ARN of the IAM role |
| `role_name` | Name of the IAM role |
| `aws_account_id` | AWS Account ID for GitHub environment config |
| `aws_region` | AWS Region |
| `oidc_provider_arn` | ARN of the OIDC provider |
| `github_actions_config` | Complete config for GitHub Actions setup |
| `enabled_policies` | Summary of enabled policies |
| `next_steps` | Instructions for completing setup |

## State Management

**Important**: The bootstrap module's state should be stored securely but separately from the infrastructure it enables.

Options:
1. **Local state with backup**: Store state locally and back up to a secure location
2. **S3 with CLI credentials**: Use the same state bucket but access with CLI credentials

## Troubleshooting

### Error: Role Does Not Exist

If you see "Role does not exist" errors in workflows:
1. Verify the bootstrap was applied successfully
2. Check `AWS_ACCOUNT_ID` matches the account where bootstrap was run
3. Verify `AWS_ROLE_NAME` matches the `role_name` variable

### Error: Not Authorized to Perform AssumeRoleWithWebIdentity

1. Check that the branch matches the allowed patterns for the account type
2. Verify the GitHub environment name matches the account type's environments
3. Confirm the repository is either the `container_repo` or in `application_repos`

### Error: OIDC Provider Already Exists

Set `create_oidc_provider = false` if the provider already exists in the account.

## Security Considerations

1. **Least Privilege**: Disable unused permission sets (e.g., `enable_rds_access = false`)
2. **Account Separation**: Use separate AWS accounts for different environments
3. **Branch Restrictions**: Production accounts only allow `main` branch
4. **Audit Trail**: All role assumptions are logged in CloudTrail
5. **Session Duration**: Keep `max_session_duration` at 3600 for security
