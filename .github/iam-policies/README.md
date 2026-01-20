# IAM Policies for GitHub Actions

This directory contains split IAM policies for the GitHub Actions deployment role. This approach provides better security through:

- **Principle of least privilege** - Each policy focuses on specific services
- **Granular resource constraints** - Using ARN patterns instead of wildcards
- **Conditional access** - PassRole restricted to specific services
- **Maintainability** - Easy to understand and modify individual policies

## Policy Files

1. **01-eks-core.json** - EKS cluster, node groups, add-ons, and access management
2. **02-networking.json** - VPC, subnets, security groups, load balancers, and VPC endpoints
3. **03-compute.json** - EC2 instances, launch templates, and auto-scaling
4. **04-storage.json** - RDS/Aurora, EFS, ElastiCache, and KMS encryption
5. **05-iam.json** - IAM roles, policies, OIDC providers (with security conditions)
6. **06-supporting-services.json** - S3, DynamoDB, Route53, ACM, CloudWatch, STS

## Applying Policies

### Option 1: Create Individual Managed Policies (Recommended)

Create each policy as a separate AWS managed policy:

```bash
aws iam create-policy \
  --policy-name GitHubActions-EKS-Core \
  --policy-document file://.github/iam-policies/01-eks-core.json

aws iam create-policy \
  --policy-name GitHubActions-Networking \
  --policy-document file://.github/iam-policies/02-networking.json

# Repeat for all policies...
```

Then attach all policies to your GitHub Actions role:

```bash
ROLE_NAME="github-actions-deployment-role"

aws iam attach-role-policy \
  --role-name $ROLE_NAME \
  --policy-arn arn:aws:iam::ACCOUNT_ID:policy/GitHubActions-EKS-Core

aws iam attach-role-policy \
  --role-name $ROLE_NAME \
  --policy-arn arn:aws:iam::ACCOUNT_ID:policy/GitHubActions-Networking

# Repeat for all policies...
```

### Option 2: Inline Policies

Alternatively, attach as inline policies (limit: 10,240 characters total):

```bash
ROLE_NAME="github-actions-deployment-role"

aws iam put-role-policy \
  --role-name $ROLE_NAME \
  --policy-name EKS-Core \
  --policy-document file://.github/iam-policies/01-eks-core.json
```

## Security Improvements Over Single Policy

### Resource ARN Constraints
- EKS resources: `arn:aws:eks:*:*:cluster/*-riai-*`
- IAM roles: `arn:aws:iam::*:role/*-riai-*`
- S3 buckets: `arn:aws:s3:::devops-ot-statefiles-*`

### IAM PassRole Conditions
```json
"Condition": {
  "StringEquals": {
    "iam:PassedToService": [
      "eks.amazonaws.com",
      "ec2.amazonaws.com"
    ]
  }
}
```

### Service-Linked Role Restrictions
```json
"Condition": {
  "StringLike": {
    "iam:AWSServiceName": [
      "eks.amazonaws.com",
      "autoscaling.amazonaws.com"
    ]
  }
}
```

### KMS Encryption Restrictions
```json
"Condition": {
  "StringLike": {
    "kms:ViaService": [
      "rds.*.amazonaws.com",
      "elasticfilesystem.*.amazonaws.com"
    ]
  }
}
```

## Migration from Single Policy

1. Create all new managed policies using the files in this directory
2. Attach the new policies to your GitHub Actions role
3. Test a deployment to ensure all permissions work
4. Remove the old single-policy once verified

## Character Counts

- 01-eks-core.json: ~1,800 chars
- 02-networking.json: ~2,400 chars
- 03-compute.json: ~1,600 chars
- 04-storage.json: ~2,200 chars
- 05-iam.json: ~2,400 chars
- 06-supporting-services.json: ~2,000 chars

**Total: ~12,400 characters** (well within AWS limits when split)

Each individual policy is well under the 6,144 character limit for managed policies.
