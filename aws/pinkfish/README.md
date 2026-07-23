# Pinkfish OpenTofu root

This directory is the dedicated state root for PinkConnect, MCPfarm, and their
supporting AWS infrastructure. The deployment workflow supplies the S3 backend;
do not add backend credentials or a fixed state key here.

## Scope

The root manages:

- immutable, encrypted, scan-on-push ECR repositories;
- a two-AZ VPC, public/private subnets, NAT, routes, optional endpoints, and
  optional encrypted VPC flow logs;
- KMS keys, least-privilege security groups, DocumentDB, and AWS Backup;
- ARM64 ECS/Fargate clusters, task definitions, services, IAM, autoscaling,
  ALBs, HTTPS listeners, logs, and deployment alarms;
- Route53, optional CloudFront, regional/edge WAF, and operational alarms;
- non-sensitive output parameters under
  `/${environment_name}/riai/pinkfish`.

Both ALBs explicitly use
`ELBSecurityPolicy-TLS13-1-2-2021-06`. Production-only resilience and
cost-bearing controls are enabled by `tfvars/production.tfvars`; they remain
off or reduced in sandbox.

## Required external inputs

The workflow combines `tfvars/base.tfvars`, one environment profile, and
protected environment values. At minimum provide:

- `environment_name`;
- `regional_certificate_arn`;
- `route53_zone_id`, `pinkconnect_hostname`, and `mcpfarm_hostname` when DNS is
  enabled;
- `cloudfront_certificate_arn` and `pinkconnect_origin_hostname` when
  CloudFront is enabled;
- `alb_access_logs_bucket` when ALB logging is enabled;
- `cloudfront_logs_bucket_domain_name` when CloudFront logging is enabled;
- an optional existing cross-region `backup_copy_destination_vault_arn`.

Certificates are referenced, never created. Verify their SANs before apply.
In particular, `*.riai-le.accenture.com` does not cover
`mcp.pinkfish-sandbox.riai-le.accenture.com`; retain that name only after a
matching certificate is attached.

## Release selectors and secrets

Images are read from persistent, release-owned SSM selectors:

```text
/${environment}/riai/pinkfish/releases/bundle_version
/${environment}/riai/pinkfish/releases/pinkconnect_image_uri
/${environment}/riai/pinkfish/releases/pinkconnect_image_digest
/${environment}/riai/pinkfish/releases/mcpfarm_image_uri
/${environment}/riai/pinkfish/releases/mcpfarm_image_digest
```

The task definition joins each repository URI to a validated `sha256:` digest.
This root never builds, uploads, or stores image tarballs.

Runtime secrets must already exist as SSM `SecureString` parameters. OpenTofu
accepts only their names and constructs ARNs; it never reads their values.
Defaults are under `/${environment}/riai/pinkfish/runtime/`. PinkConnect-created
connection secrets remain in Secrets Manager under
`pinkconnect_secret_store_prefix`. The current application cannot select a KMS
key for those created secrets, so they continue to use the account-managed key.

## DocumentDB adoption

AWS provider `~> 6.26` exposes `manage_master_user_password` for DocumentDB.
New deployments should leave `docdb_manage_master_user_password = true`;
Secrets Manager owns the generated password and state contains only secret
metadata. For an existing cluster with a legacy password, set it to `false`
during import and omit `master_password` entirely. Enabling managed credentials
is a separate reviewed rotation coordinated with the external MongoDB URI.

`prevent_destroy` is always active on the cluster. Deletion protection and
Backup Vault Lock are profile controls and should be enabled only after import,
backup, and restore rehearsal. Never use `tofu destroy` as database rollback.

## Adoption workflow

1. Capture stack templates, live settings, image digests, DNS, certificates,
   task revisions, and a verified DocumentDB recovery point.
2. Apply CloudFormation retention policies and freeze all competing changes.
3. Initialize the externally configured dedicated backend.
4. Import each resource with its live identifier. Representative identifiers
   are VPC/subnet IDs, ECR repository names, DocumentDB cluster/instance names,
   ECS cluster/service names, ALB/target-group/listener ARNs, and Route53
   `ZONE_RECORD_TYPE` IDs. Existing SSM outputs must also be imported because
   AWS provider 6 removed the legacy `overwrite` argument.
5. Reconcile provider-normalized defaults until protected resources have a
   no-replacement plan.
6. Detach only retained resources from CloudFormation, then apply ownership
   tags and non-sensitive SSM outputs.
7. Apply credential rotation, encryption, endpoints, WAF/logging, HA,
   CloudFront, and backup hardening as separate reviewed plans.

Import concern: provider normalization commonly differs for DocumentDB
parameter groups/windows, ALB attributes, target-group health checks, ECS
deployment settings, and standalone security-group rules. Do not accept a
replacement of DocumentDB, either ALB, either ECS service, DNS, or a
certificate reference. Existing CloudFormation ownership must be detached
before OpenTofu performs updates.

## Deployment model

Unlike other modules in this repository that deploy per-environment (devops18,
prod01, etc.), Pinkfish uses a **per-account** model — one deployment per AWS
account, matching the IAM bootstrap pattern.

- Input: `account` (SANDBOX, ENGINEERING, PRODUCTION)
- State key: `pinkfish_<account_lower>.tfstate` (e.g., `pinkfish_sandbox.tfstate`)
- Approval environment: `pinkfish-<account_lower>` (e.g., `pinkfish-sandbox`)
- SSM path: `/${environment_name}/riai/pinkfish/...`

The `environment_name` variable controls the SSM namespace. It defaults to the
account name (lowercase) but can be overridden via the `PINKFISH_ENVIRONMENT_NAME`
repository variable for cases where the SSM path must match existing parameter
paths (e.g., `pinkfish-sandbox`).

## Deployment modes

| Mode | Purpose | Creates | Skips |
|------|---------|---------|-------|
| `bootstrap` | Provision prerequisites before first image push | VPC, subnets, NAT, ECR, KMS, DocumentDB, ALBs, SGs, Route53 | ECS clusters/services/tasks, autoscaling, release SSM reads |
| `full` | Complete platform with running services | Everything above + ECS, task definitions, autoscaling, monitoring | Nothing |

Set via `deployment_mode` variable or workflow input.

## GitHub Environment variables

These are **repository-level** variables (not per-environment), since Pinkfish
deploys per-account:

| Variable | Required | Description |
|----------|----------|-------------|
| `PINKFISH_ENABLED` | Yes | `true` to include in drift detection |
| `PINKFISH_ENVIRONMENT_NAME` | Optional | SSM path namespace override (defaults to account_lower) |
| `PINKFISH_ROUTE53_HOSTED_ZONE_ID` | Full | Route53 zone containing service DNS |
| `PINKFISH_PINKCONNECT_DOMAIN` | Full | PinkConnect public hostname |
| `PINKFISH_PINKCONNECT_ORIGIN_DOMAIN` | CloudFront | ALB origin hostname (distinct from CDN hostname) |
| `PINKFISH_MCPFARM_DOMAIN` | Full | MCPfarm primary hostname |
| `PINKFISH_MCPFARM_DOMAIN_ALIASES_JSON` | Optional | JSON list of additional MCPfarm DNS aliases |
| `PINKFISH_ALB_CERTIFICATE_ARN` | Full | ACM regional certificate for both ALBs |
| `PINKFISH_CLOUDFRONT_CERTIFICATE_ARN` | CloudFront | us-east-1 ACM certificate for CloudFront |
| `PINKFISH_ALARM_SNS_TOPIC_ARN` | Optional | SNS topic for CloudWatch alarm actions |

Standard repository variables (`AWS_ACCOUNT_NAME`, `AWS_REGION`, `ENVIRONMENT_TYPE`,
`CLIENT_ID`, `PRODUCT`, `OWNER`, `MANAGED_BY`, `OT_BACKEND_BUCKET_*`) also apply.

## Environment profiles (tfvars)

| Profile | NAT | DocDB | ECS tasks | Features |
|---------|-----|-------|-----------|----------|
| `sandbox` | 1 | 1× db.t3.medium | 1 per service | Spot, no KMS/WAF/CloudFront/backup/alarms |
| `development` | 1 | 1× db.t3.medium | 1 per service | Same as sandbox |
| `test` | 1 | 1× db.t3.medium | 1–2 per service | Minimal, max_count=2 |
| `performance` | 2 | 2× db.r6g.large | 2 per service | VPC endpoints, KMS, WAF, backup, alarms |
| `production` | 2 | 2× db.r6g.large | 2–10 per service | All features, deletion protection, vault lock, 365-day logs |

## Workflows

| Workflow | File | Purpose |
|----------|------|---------|
| Deployment | `.github/workflows/ot_pinkfish_aws_deployment.yml` | Plan/apply/destroy with bootstrap/full modes |
| Release | `.github/workflows/pinkfish_release.yml` | Validate ECR images, publish SSM selectors, trigger deploy |
| Import | `.github/workflows/ot_tofu_import.yml` | Resource import (pinkfish module supported) |
| Drift | `.github/workflows/ot_drift_detection.yml` | Scheduled drift detection (component 13) |

## Runbooks and scripts

| Document | Path | Purpose |
|----------|------|---------|
| Image promotion | `docs/runbooks/pinkfish-image-promotion.md` | Manual tarball → ECR procedure |
| CloudFormation migration | `docs/runbooks/pinkfish-cloudformation-to-opentofu.md` | Full import/cutover runbook |
| Operations | `docs/runbooks/pinkfish-operations.md` | Day-2 operations reference |
| Backup & restore | `docs/runbooks/pinkfish-backup-restore.md` | DocumentDB backup/restore procedures |
| Inventory export | `scripts/pinkfish/Export-PinkfishInventory.ps1` | Read-only AWS resource discovery |
| Prerequisites check | `scripts/pinkfish/Test-PinkfishPrerequisites.ps1` | Validate SSM/ECR/ACM prerequisites |
| Endpoint check | `scripts/pinkfish/Test-PinkfishEndpoints.ps1` | Verify HTTPS endpoints post-deploy |

All scripts are read-only, default to account `787673060237` / `us-east-1`, verify the
caller account, never print secret values, and fail explicitly on errors.

## Architecture decisions

1. Dedicated state root (`pinkfish_<env>.tfstate`) — not part of `aws/products`.
2. Both ALBs enforce `ELBSecurityPolicy-TLS13-1-2-2021-06` permanently.
3. Task definitions use `repository@sha256:digest` — no mutable tags in ECS.
4. Vendor tarballs never enter GitHub, Actions, or any workflow.
5. Runtime secrets are referenced by ARN only — values never in state or logs.
6. DocumentDB has `prevent_destroy` — use backup/restore, never `tofu destroy` as rollback.
7. Certificate `*.riai-le.accenture.com` does not cover two-level subdomains like
   `mcp.pinkfish-sandbox.riai-le.accenture.com` — requires separate cert or flattened name.

## Known deployment (sandbox)

- Account: `787673060237`, Region: `us-east-1`
- CloudFormation stacks: `pinkconnect-ecs`, `mcpfarm-ecs`
- ALBs: `pinkconnect-alb`, `mcpfarm-alb`
- Endpoints: `pinkfish-sandbox.riai-le.accenture.com`,
  `mcp.pinkfish-sandbox.riai-le.accenture.com`,
  `mcp-pinkfish-sandbox.riai-le.accenture.com`

## Validation

From this directory:

```powershell
tofu fmt -check -recursive .
tofu init -backend=false
tofu validate
tofu test
```

Also review the provider lock file and run the repository Checkov workflow.
After apply, verify ECS stability, target health, TLS 1.0/1.1 rejection,
TLS 1.2/1.3 success, DNS/certificate coverage, WAF logging, alarms, backup
completion, and a tested restore.
