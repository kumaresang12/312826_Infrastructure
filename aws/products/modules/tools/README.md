# Tools Module

Creates the authentication and data-persistence infrastructure for the **Tools** product: a Keycloak confidential backend client, realm roles and groups, Aurora database initialization jobs, and SSM parameter outputs consumed by the application pipeline.

> The Tools module is intentionally lightweight — it provides no public SPA client and no ECS/IAM compute resources. All runtime infrastructure (pods, services) is deployed separately via the application pipeline.

---

## Resources Created

### Keycloak

| Resource | Type | Details |
|----------|------|---------|
| `tools-backend-core` | OIDC Client (CONFIDENTIAL) | Service-account client; standard flow and token exchange enabled |
| `tools_admin` | Realm Role | Full administrative access to Tools |
| `tools_executor` | Realm Role | Executor-level access |
| `manager`, `viewer` | Client Roles | Scoped to `tools-backend-core` |
| `tools_admin` | Group (legacy) | Mapped to `tools_admin` realm role |
| `tools_executor` | Group (legacy) | Mapped to `tools_executor` realm role |
| `tools-tools_admin` | Group (RIAI-9167) | Generic group; enabled when `enable_granular_env_access = true` |
| `tools-tools_executor` | Group (RIAI-9167) | Generic group |
| IDP Mappers | OIDC group mappers | External-IDP group sync; enabled when `enable_oidc_role_mappers = true` |

### AWS

| Resource | Purpose |
|----------|---------|
| `/<env>/riai/tools/backend_client_id` (SSM) | Keycloak client ID of `tools-backend-core` |
| `/<env>/riai/tools/backend_client_secret` (SSM, SecureString) | Keycloak client secret |
| `/<env>/riai/tools/db/<name>/user` (SSM) | DB user (per `tools_databases` entry) |
| `/<env>/riai/tools/db/<name>/password` (SSM, SecureString) | DB password |
| `/<env>/riai/tools/db/<name>/database` (SSM) | DB name |

### Kubernetes

| Resource | Purpose |
|----------|---------|
| `kubernetes_namespace.tools_db` | Namespace for Aurora DB init jobs |
| `kubectl_manifest` — ConfigMap | SQL init script (one per database in `tools_databases`) |
| `kubectl_manifest` — Secret | Base64-encoded PostgreSQL admin credentials |
| `kubectl_manifest` — Job | Database init job; creates DB, user, schema, and grants |

---

## SSM Parameters Written

| Path | Content |
|------|---------|
| `/<env>/riai/tools/backend_client_id` | Keycloak client ID |
| `/<env>/riai/tools/backend_client_secret` | Keycloak client secret (SecureString) |
| `/<env>/riai/tools/db/<name>/user` | DB user |
| `/<env>/riai/tools/db/<name>/password` | DB password (SecureString) |
| `/<env>/riai/tools/db/<name>/database` | DB name |

---

## Configuration

### Feature Flags

| Variable | Default | Description |
|----------|---------|-------------|
| `enable_tools` | `true` | Master flag; must be `true` for any resource to be created |
| `enable_oidc_role_mappers` | `true` | Create external-IDP group mappers in Keycloak |
| `enable_granular_env_access` | `false` | Create new generic groups (RIAI-9167 pattern) |

### Key Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `tools_namespace` | `tools` | Kubernetes namespace (used for reference; no IRSA is created) |
| `tools_db_namespace` | `tools-db` | Kubernetes namespace for DB init jobs |
| `tools_databases` | `{}` | Map of Aurora databases to initialise |
| `keycloak_default_group_mode` | `permissive` | Controls which roles are pre-assigned to the default RIAI group |

---

## Dependencies

| Dependency | Source | How it is consumed |
|------------|--------|--------------------|
| Aurora endpoint, admin credentials | Aurora pipeline | Required for database init jobs |
| `authorized_<oidc_alias>` realm role | Keycloak pipeline | Only when `enable_granular_env_access = true` |
