# Canvas Module

Creates the additional infrastructure stack for the **Canvas** product: Keycloak authentication clients, an IRSA role for the backend service account, an optional ECS Fargate substrate for user-generated codegen apps, an S3 bucket for builder-agent artefacts, Aurora database initialization jobs, and all supporting IAM/SSM resources.

---

## Resources Created

### Keycloak

| Resource | Type | Details |
|----------|------|---------|
| `canvas-web-core` | OIDC Client (PUBLIC) | SPA client with PKCE (S256), standard flow enabled |
| `canvas-backend-core` | OIDC Client (CONFIDENTIAL) | Service-account client, token exchange enabled |
| `canvas_project_owner` | Realm Role | Grants project-owner access across Canvas |
| `manager`, `viewer` | Client Roles | Scoped to `canvas-web-core` and `canvas-backend-core` |
| `canvas_project_owners` | Group (legacy) | Mapped to realm role; kept for backwards compatibility |
| `canvas_project_owners_new` | Group (RIAI-9167) | Generic group without realm role; enabled when `enable_granular_env_access = true` |
| Protocol Mappers | Groups, realm roles, username, email | Attached to `canvas-web-core` |
| IDP Mappers | OIDC group mappers | External-IDP group sync; enabled when `enable_oidc_role_mappers = true` |

### AWS

| Resource | Purpose |
|----------|---------|
| `aws_s3_bucket.builder_agent_artefacts` | Stores artefacts produced by Canvas builder agents |
| `aws_iam_role.canvas_backend` | IRSA role; OIDC trust policy scoped to `canvas_namespace` / `canvas_service_account_name` |
| `aws_iam_policy.canvas_agent_access` | Allows pods to call `bedrock:InvokeAgent`, `Retrieve`, `RetrieveAndGenerate` |
| `aws_iam_policy.canvas_agent_creation` | Allows pods to create/manage Bedrock agents and knowledge bases |
| `aws_ecs_cluster.codegen_apps` | Fargate cluster hosting user-generated codegen apps (guarded by `enable_codegen_apps`) |
| `aws_lb` (codegen-apps ALB) | HTTPS application load balancer for codegen-apps |
| `aws_security_group` (ALB + task) | Ingress/egress rules for the codegen-apps cluster |
| `aws_cloudwatch_log_group` | `/aws/ecs/<env>/canvas-codegen-apps` |
| `aws_iam_role` (task execution + task) | ECS task execution role (ECR pull, CloudWatch) and shared task role (Bedrock, S3, Lambda, ECR) |
| `aws_wafv2_web_acl` | WAF in monitoring (COUNT) mode on the codegen-apps ALB; guarded by `codegen_apps_enable_waf` |

### Kubernetes

| Resource | Purpose |
|----------|---------|
| `kubernetes_namespace.canvas_db` | Namespace for Aurora DB init jobs |
| `kubectl_manifest` — ConfigMap | SQL init script (one per database in `canvas_databases`) |
| `kubectl_manifest` — Secret | Base64-encoded PostgreSQL admin credentials |
| `kubectl_manifest` — Job | Database init job; creates DB, user, schema, and grants |

---

## SSM Parameters Written

| Path | Content |
|------|---------|
| `/<env>/riai/canvas/client_id` | Keycloak client ID of `canvas-web-core` |
| `/<env>/riai/canvas/backend_client_id` | Keycloak client ID of `canvas-backend-core` |
| `/<env>/riai/canvas/backend_client_secret` | Keycloak client secret (SecureString) |
| `/<env>/riai/canvas/keycloak_realm` | Realm name |
| `/<env>/riai/canvas/keycloak_url` | Keycloak external URL |
| `/<env>/riai/canvas/external_url` | Canvas application URL |
| `/<env>/riai/canvas/irsa/role_arn` | IRSA role ARN (only when `enable_irsa = true`) |
| `/<env>/riai/canvas/builder_agent_artifacts_bucket` | S3 bucket name |
| `/<env>/riai/canvas/db/<name>/user` | DB user (per `canvas_databases` entry) |
| `/<env>/riai/canvas/db/<name>/password` | DB password (SecureString) |
| `/<env>/riai/canvas/db/<name>/database` | DB name |

---

## Configuration

### Feature Flags

| Variable | Default | Description |
|----------|---------|-------------|
| `enable_irsa` | `false` | Create IRSA role for the Canvas backend service account |
| `enable_codegen_apps` | `true` | Deploy ECS Fargate substrate for user-generated codegen apps |
| `enable_oidc_role_mappers` | `true` | Create external-IDP group mappers in Keycloak |
| `enable_granular_env_access` | `false` | Create new generic groups (RIAI-9167 pattern) |

### Key Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `canvas_namespace` | `canvas` | Kubernetes namespace used in the IRSA trust policy |
| `canvas_service_account_name` | `canvas-backend` | Kubernetes service account for IRSA |
| `canvas_databases` | `{}` | Map of Aurora databases to initialise |
| `codegen_apps_base_domain` | _(auto-constructed)_ | Base domain for codegen-app host names |
| `codegen_apps_acm_certificate_arn` | `""` | ACM cert for codegen-apps ALB (required when `enable_codegen_apps = true`) |
| `codegen_apps_enable_fargate_spot` | `true` | Add FARGATE_SPOT capacity provider |
| `keycloak_default_group_mode` | `permissive` | Controls which roles are pre-assigned to the default RIAI group |

---

## Dependencies

| Dependency | Source | How it is consumed |
|------------|--------|--------------------|
| EKS OIDC provider ARN / URL | Foundation pipeline (SSM) | Required for IRSA when `enable_irsa = true` |
| VPC ID, EKS subnets, gateway subnets | Network pipeline (SSM) | Required for codegen-apps ECS cluster and ALB |
| Aurora endpoint, admin credentials | Aurora pipeline | Required for database init jobs |
| `canvas-opa-manager` Keycloak role | SecGov pipeline | Looked up via `data "keycloak_role"` |
| `authorized_<oidc_alias>` realm role | Keycloak pipeline | Only when `enable_granular_env_access = true` |
