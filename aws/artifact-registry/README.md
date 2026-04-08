# Artifact Registry Terraform Module

This module creates the infrastructure required for the **build-once-deploy-many** strategy.

## Overview

The build-once-deploy-many pattern ensures:
- Applications are built once (in the master account)
- Artifacts (Docker images, manifests) are stored centrally
- Images are replicated to each secondary account during promotion
- Deployments use the local account's artifacts (no cross-account runtime dependencies)

## Components Created

### In Master Account (main.tf)
- **S3 Bucket** (`riai-deployment-artifacts`) - Stores K8s manifests, Helm charts, artifact metadata
- **IAM Roles**:
  - `github-actions-s3-read` - For CI/CD repo to read artifacts during deployment
  - `github-actions-s3-write` - For application repos to publish artifacts after build
  - `github-actions-ecr-read` - For CI/CD repo to read images during promotion

### In Secondary Accounts (ecr-push-role.tf)
- **IAM Role** `github-actions-ecr-push` - For CI/CD repo to push replicated images

## Usage

### 1. Deploy to Master Account (Source)

```hcl
module "artifact_registry" {
  source = "./artifact-registry"
  
  environment = "dev"
  
  # master_account_id defaults to current account if not specified
  # master_account_id = "222222222222"
  
  secondary_account_ids = [
    "111111111111",  # sandbox
    "333333333333",  # staging
    "444444444444"   # production
  ]
  
  github_org       = "Accenture-NEU"
  github_repo_cicd = "312826_ci-cd"
  
  github_repos_build = [
    "312826_architecture_blueprints",
    "312826_my-service",
    "312826_another-app"
  ]
  
  tags = {
    Project = "riai"
    Team    = "sre-devops"
  }
}
```

### 2. Deploy ECR Push Role to Secondary Accounts

Deploy `ecr-push-role.tf` separately in each secondary account (staging, production, etc.):

```hcl
module "ecr_push_role" {
  source = "./ecr-push-role"
  
  github_org       = "Accenture-NEU"
  github_repo_cicd = "312826_ci-cd"
  
  ecr_repository_prefixes = [
    "sre-devops/*"
  ]
}
```

## S3 Bucket Structure

```
s3://riai-deployment-artifacts/
├── applications/
│   ├── <app-name>/
│   │   ├── <version>/
│   │   │   ├── artifact-manifest.json
│   │   │   ├── k8s-manifests.tar.gz
│   │   │   └── helm-chart.tgz
│   │   └── LATEST
│   └── ...
├── promotions/
│   ├── <date>/
│   │   └── <app>-<version>-<target>.json
│   └── ...
└── shared-charts/
    └── ...
```

## Required GitHub Repository Variables

Set these in the 312826_ci-cd repository settings:

| Variable | Description |
|----------|-------------|
| `MASTER_ACCOUNT_ID` | AWS Account ID for the master environment (artifact source) |
| `SECONDARY_ACCOUNT_IDS` | Comma-separated list of secondary account IDs |

## Outputs

| Output | Description |
|--------|-------------|
| `master_account_id` | AWS Account ID of the master account |
| `secondary_account_ids` | List of secondary account IDs with cross-account access |
| `artifacts_bucket_name` | Name of the S3 bucket |
| `artifacts_bucket_arn` | ARN of the S3 bucket |
| `github_actions_s3_read_role_arn` | Role ARN for reading from S3 |
| `github_actions_s3_write_role_arn` | Role ARN for writing to S3 |
| `github_actions_ecr_read_role_arn` | Role ARN for reading from ECR |
| `github_actions_ecr_push_role_arn` | Role ARN for pushing to ECR (secondary accounts) |
