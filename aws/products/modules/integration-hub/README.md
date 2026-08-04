# Integration Hub Module

Creates the additional infrastructure stack for the **Integration Hub** product: Keycloak authentication clients, an unconditional IRSA role for the Hub's Kubernetes service account, an optional ECS Fargate substrate for IH-Agents, an optional EKS IRSA role for Forward-Engineering Agents, Aurora database initialization, and all supporting IAM/SSM resources.

---

## Resources Created

### Keycloak

| Resource | Type | Details |
|----------|------|---------|
| `integration-hub-web-core` | OIDC Client (PUBLIC) | SPA client; standard flow enabled |
| `integration-hub-backend-core` | OIDC Client (CONFIDENTIAL) | Service-account client, token exchange enabled |
| `integration_hub_admin` | Realm Role | Full administrative access to Integration Hub |
| `integration_hub_executor` | Realm Role | Executor-level access |
| `manager`, `viewer` | Client Roles | Scoped to both web and backend clients |
| `integration_hub_admin` | Group (legacy) | Mapped to `integration_hub_admin` realm role |
| `integration_hub_executor` | Group (legacy) | Mapped to `integration_hub_executor` realm role |
| `integration_hub-ih_admin` | Group (RIAI-9167) | Generic group; enabled when `enable_granular_env_access = true` |
| `integration_hub-ih_executor` | Group (RIAI-9167) | Generic group |
| Protocol Mappers | Groups, realm roles, username, email | Attached to `integration-hub-web-core` |
| IDP Mappers | OIDC group mappers | External-IDP group sync; enabled when `enable_oidc_role_mappers = true` |

### AWS — IRSA (Integration Hub Service Account)

| Resource | Purpose |
|----------|---------|
| `aws_iam_role.integration_hub` | IRSA role (`<env>-integration-hub-irsa`); OIDC trust policy scoped to `integration_hub_namespace` / `integration_hub_service_account_name` |
| `aws_iam_policy.vscode_uploads` | Allows Hub pods to read/write the VSCode uploads S3 bucket |

### AWS — IH-Agents ECS Fargate Substrate (`enable_ih_agents = true`)

| Resource | Purpose |
|----------|---------|
| `aws_ecs_cluster.ih_agents` | Fargate cluster hosting IH-Agent containers |
| `aws_lb` (ih-agents ALB) | HTTPS application load balancer for IH-Agents |
| `aws_security_group` (ALB + task) | Ingress/egress rules for the IH-Agents cluster |
| `aws_cloudwatch_log_group` | `/aws/ecs/<env>/ih-agents` |
| `aws_iam_role.ih_agents_task_execution` | ECS task execution role (ECR pull, CloudWatch, SSM, Secrets Manager, KMS decrypt) |
| `aws_iam_role.ih_agents_task` | Shared task role with Bedrock, Lambda, ECR, S3, IAM, Logs, Secrets Manager permissions |
| `aws_wafv2_web_acl` | WAF in monitoring (COUNT) mode on the IH-Agents ALB; guarded by `ih_agents_enable_waf` |

IH-Agents cluster metadata is published to SSM for consumption by the application deployment pipeline:

| Path | Content |
|------|---------|
| `/<env>/riai/integration_hub/ih-agents/cluster_arn` | ECS cluster ARN |
| `/<env>/riai/integration_hub/ih-agents/alb_arn` | ALB ARN |
| `/<env>/riai/integration_hub/ih-agents/https_listener_arn` | HTTPS listener ARN |
| `/<env>/riai/integration_hub/ih-agents/alb_security_group_id` | ALB security group ID |
| `/<env>/riai/integration_hub/ih-agents/task_execution_role_arn` | Task execution role ARN |
| `/<env>/riai/integration_hub/ih-agents/task_role_arn` | Task role ARN |
| `/<env>/riai/integration_hub/ih-agents/log_group_name` | CloudWatch log group name |

### AWS — Forward-Engineering Agents IRSA (`enable_forward_eng_agents_irsa = true`)

| Resource | Purpose |
|----------|---------|
| `aws_iam_role.forward_eng_agents` | IRSA role (`<env>-integration-hub-forward-eng-agents-irsa`); OIDC trust policy scoped to namespace `ih-agent` / service account `agents-serviceaccount` |
| `aws_iam_role_policy.forward_eng_agents` | Inline policy granting Bedrock inference, S3 (builder artefacts bucket), Lambda management, IAM PassRole for `lambdaExecutionRole`, and CloudWatch Logs |

### AWS — SSM Parameters (Keycloak & App)

| Path | Content |
|------|---------|
| `/<env>/riai/integration_hub/client_id` | Keycloak client ID of `integration-hub-web-core` |
| `/<env>/riai/integration_hub/backend_client_id` | Keycloak client ID of `integration-hub-backend-core` |
| `/<env>/riai/integration_hub/backend_client_secret` | Keycloak client secret (SecureString) |
| `/<env>/riai/integration_hub/keycloak_realm` | Realm name |
| `/<env>/riai/integration_hub/keycloak_url` | Keycloak external URL |
| `/<env>/riai/integration_hub/external_url` | Integration Hub application URL |
| `/<env>/riai/integration_hub/irsa/role_arn` | IRSA role ARN for the Hub service account |
| `/<env>/riai/integration_hub/ih-agents/irsa_role_arn` | IRSA role ARN for Forward-Eng Agents (only when `enable_forward_eng_agents_irsa = true`) |
| `/<env>/riai/integration_hub/db/<name>/user` | DB user |
| `/<env>/riai/integration_hub/db/<name>/password` | DB password (SecureString) |
| `/<env>/riai/integration_hub/db/<name>/database` | DB name |

### Kubernetes

| Resource | Purpose |
|----------|---------|
| `kubernetes_namespace.integrationhub_db` | Namespace for Aurora DB init jobs |
| `kubectl_manifest` — ConfigMap | SQL init script (one per database in `integrationhub_databases`) |
| `kubectl_manifest` — Secret | Base64-encoded PostgreSQL admin credentials |
| `kubectl_manifest` — Job | Database init job; creates DB, user, schema, and grants |

---

## Configuration

### Feature Flags

| Variable | Default | Description |
|----------|---------|-------------|
| `enable_ih_agents` | `true` | Deploy ECS Fargate substrate for IH-Agent containers |
| `enable_forward_eng_agents_irsa` | `false` | Create IRSA role for Forward-Engineering Agents running in EKS |
| `enable_oidc_role_mappers` | `true` | Create external-IDP group mappers in Keycloak |
| `enable_granular_env_access` | `false` | Create new generic groups (RIAI-9167 pattern) |

### Key Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `integration_hub_namespace` | `integration-hub-v3` | K8s namespace used in the Hub IRSA trust policy |
| `integration_hub_service_account_name` | `integration-hub` | K8s service account for Hub IRSA |
| `ih_agents_base_domain` | _(auto-constructed)_ | Base domain for IH-Agent host names |
| `ih_agents_acm_certificate_arn` | `""` | ACM cert for IH-Agents ALB (required when `enable_ih_agents = true`) |
| `ih_agents_enable_waf` | `false` | Enable WAF on the IH-Agents ALB |
| `ih_agents_enable_fargate_spot` | `true` | Add FARGATE_SPOT capacity provider |
| `forward_eng_agents_namespace` | `ih-agent` | K8s namespace used in the Forward-Eng Agents IRSA trust policy |
| `forward_eng_agents_service_account_name` | `agents-serviceaccount` | K8s service account for Forward-Eng Agents IRSA |
| `forward_eng_agents_artefacts_bucket` | `builder-agent-artefacts` | S3 bucket for Forward-Eng Agents build artefacts |
| `integrationhub_databases` | `{}` | Map of Aurora databases to initialise |

---

## Dependencies

| Dependency | Source | How it is consumed |
|------------|--------|--------------------|
| EKS OIDC provider ARN / URL | Foundation pipeline (SSM) | Required for both IRSA roles |
| VPC ID, EKS subnets, gateway subnets | Network pipeline (SSM) | Required for IH-Agents ECS cluster and ALB |
| Aurora endpoint, admin credentials | Aurora pipeline | Required for database init jobs |
| `hub-opa-manager` Keycloak role | SecGov pipeline | Looked up via `data "keycloak_role"` |
| `broker` client `read-token` role | Keycloak pipeline | Used for token-exchange flows |
| `authorized_<oidc_alias>` realm role | Keycloak pipeline | Only when `enable_granular_env_access = true` |
