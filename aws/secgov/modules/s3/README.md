# S3 + IRSA Sub-Module

Provisions an S3 bucket for Evidence API file storage and an IRSA role for EKS pod access.

## Resources Created

### S3 Bucket
- Bucket name: `{lower(client_id)}-{environment_name}-secgov-evidence`
- Versioning enabled
- Server-side encryption (SSE-KMS; customer-managed key or AWS managed key `aws/s3`)
- All public access blocked
- Lifecycle rules: noncurrent versions → STANDARD_IA (30d) → expire (90d)

### IRSA Role
- IAM role with `sts:AssumeRoleWithWebIdentity` trust policy
- Scoped to the Evidence API Kubernetes ServiceAccount
- Least-privilege S3 policy: `s3:GetObject`, `s3:PutObject`, `s3:DeleteObject`, `s3:ListBucket`

### Kubernetes ServiceAccount
- Created by this module (`kubernetes_service_account.evidence_api_sa`) with the `eks.amazonaws.com/role-arn` annotation pre-configured
- **Do not** recreate this ServiceAccount in application manifests — reference the existing one instead

## Inputs

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `environment_name` | string | — | Environment name (e.g., devops18) |
| `client_id` | string | — | Client identifier |
| `eks_oidc_provider_arn` | string | — | EKS OIDC provider ARN |
| `eks_oidc_provider_url` | string | — | EKS OIDC provider URL |
| `service_account_name` | string | `evidence-api-sa` | K8s ServiceAccount name (created by this module) |
| `secgov_namespace` | string | `security-api` | K8s namespace |
| `create_namespace` | bool | `true` | Whether to create the K8s namespace |
| `force_destroy` | bool | `false` | Force-delete bucket even if non-empty (use only for ephemeral envs) |
| `kms_key_arn` | string | `""` | Customer-managed KMS key ARN; empty = AWS managed key (aws/s3) |
| `access_logging_bucket` | string | `""` | S3 bucket name for access logs; empty = logging disabled |
| `noncurrent_transition_days` | number | `30` | Days before transition to STANDARD_IA |
| `noncurrent_expiration_days` | number | `90` | Days before permanent deletion |
| `abort_incomplete_upload_days` | number | `7` | Days after which incomplete multipart uploads are aborted |
| `tags` | map(string) | `{}` | Tags to apply |

## Outputs

| Output | Description |
|--------|-------------|
| `bucket_name` | S3 bucket name |
| `bucket_arn` | S3 bucket ARN |
| `bucket_id` | S3 bucket ID |
| `irsa_role_arn` | IRSA role ARN |
| `irsa_role_name` | IRSA role name |
| `service_account_name` | Kubernetes ServiceAccount name |
| `namespace` | Kubernetes namespace |

## Pattern Reference

Based on `aws/opa/opa-s3.tf` (S3 bucket + IRSA for OPA bundles).
