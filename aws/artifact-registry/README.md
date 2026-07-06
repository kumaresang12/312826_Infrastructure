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
- **S3 Bucket** (`312826-riai-deployment-artifacts`) - Stores K8s manifests, Helm charts, artifact metadata
- **IAM Roles**:
  - `github-actions-s3-read` - For CI/CD repo to read artifacts during deployment
  - `github-actions-s3-write` - For application repos to publish artifacts after build
  - `github-actions-ecr-read` - For CI/CD repo to read images during promotion

### In Secondary Accounts (ecr-push-role/)
- **IAM Roles**:
  - `github-actions-ecr-push` - For CI/CD repo to push replicated images
  - `github-actions-deploy-eks` - For CI/CD repo to deploy to EKS clusters

## Directory Structure

```
aws/artifact-registry/
├── main.tf              # Master account infrastructure (S3, IAM roles)
├── dashboard.tf         # Streamlit deployment dashboard (VPC, ALB, ECS Fargate)
├── dashboard/
│   ├── Dockerfile       # Image definition for the dashboard
│   ├── .dockerignore
│   └── app/             # Streamlit application source
│       ├── app.py
│       └── requirements.txt
├── README.md
└── ecr-push-role/       # Separate module for secondary accounts
    └── main.tf          # ECR push role + EKS deploy role
```

## Deployment Dashboard

The `dashboard.tf` file deploys a singleton Streamlit dashboard that visualizes
deployment metadata stored in the artifacts S3 bucket. It creates a dedicated
VPC, ALB, and ECS Fargate service in the master account — completely
independent of the per-environment EKS infrastructure.

**Resources created** (all in the master account):

- VPC `10.99.0.0/16` (configurable via `dashboard_vpc_cidr`) with 2 public
  subnets across AZs and an Internet Gateway
- Application Load Balancer (HTTP by default; HTTPS when
  `dashboard_acm_certificate_arn` is set)
- ECS Fargate cluster + task definition + service (Streamlit on port 8501)
- IAM task role with read-only access to the artifacts bucket
- CloudWatch log group `/aws/ecs/<project_name>-dashboard`

The image is built and pushed by the `build-dashboard-image` job in
`.github/workflows/setup-artifact-registry.yml`, which creates the ECR
repository `reinvention-ai/riai-dashboard` on demand. The ECS task definition
and service are gated on `dashboard_image_tag`, so the very first run (no
image yet) still succeeds — the VPC/ALB/cluster come up, and the service
appears once the image build completes and the apply runs again.

**Accessing the dashboard:** after the first successful apply, the URL is
exposed in the `dashboard_url` Tofu output (and shown in the workflow summary).

**HTTPS / auth:** v1 ships with HTTP-only and no app-level authentication.
Pass `dashboard_acm_certificate_arn` (workflow input) to enable HTTPS;
add Cognito or oauth2-proxy in a follow-up.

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

Deploy `ecr-push-role/` module separately in each secondary account (staging, production, etc.):

```hcl
module "ecr_push_role" {
  source = "./artifact-registry/ecr-push-role"
  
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

