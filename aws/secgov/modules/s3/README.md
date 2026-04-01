# S3 + IRSA Sub-Module

Provisions an S3 bucket for Evidence API file storage and an IRSA role for EKS pod access.

## Resources Created

### S3 Bucket
- Bucket name: `{client_id}-{environment_name}-secgov-evidence`
- Versioning enabled
- Server-side encryption (AES-256)
- All public access blocked
- Lifecycle rules: noncurrent versions → STANDARD_IA (30d) → expire (90d)

### IRSA Role
- IAM role with `sts:AssumeRoleWithWebIdentity` trust policy
- Scoped to the Evidence API Kubernetes ServiceAccount
- Least-privilege S3 policy: `s3:GetObject`, `s3:PutObject`, `s3:DeleteObject`, `s3:ListBucket`

**Note:** The Kubernetes ServiceAccount is NOT created here — it is created in the application repo's K8s manifests with the `eks.amazonaws.com/role-arn` annotation pointing to the IRSA role ARN published in SSM.

## Inputs

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `environment_name` | string | — | Environment name (e.g., devops03) |
| `client_id` | string | — | Client identifier |
| `aws_region` | string | — | AWS region |
| `eks_oidc_provider_arn` | string | — | EKS OIDC provider ARN |
| `eks_oidc_provider_url` | string | — | EKS OIDC provider URL |
| `service_account_name` | string | `evidence-api-sa` | K8s ServiceAccount name |
| `secgov_namespace` | string | `security-api` | K8s namespace |
| `noncurrent_transition_days` | number | `30` | Days before transition to STANDARD_IA |
| `noncurrent_expiration_days` | number | `90` | Days before permanent deletion |
| `tags` | map(string) | `{}` | Tags to apply |

## Outputs

| Output | Description |
|--------|-------------|
| `bucket_name` | S3 bucket name |
| `bucket_arn` | S3 bucket ARN |
| `bucket_id` | S3 bucket ID |
| `irsa_role_arn` | IRSA role ARN |
| `irsa_role_name` | IRSA role name |

## Pattern Reference

Based on `aws/opa/opa-s3.tf` (S3 bucket + IRSA for OPA bundles).
