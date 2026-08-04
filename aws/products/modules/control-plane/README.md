# Control Plane Module

Creates the infrastructure for the **Control Plane** (Super Admin) product: dual Keycloak OIDC clients (public SPA + confidential backend), realm roles and groups, Aurora database initialization jobs, and SSM parameter outputs consumed by the application pipeline.

---

## Resources Created

### Keycloak

| Resource | Type | Details |
|----------|------|---------|
| `control-plane-web-core` | OIDC Client (PUBLIC) | SPA client with configurable PKCE; standard flow enabled |
| `control-plane-backend-core` | OIDC Client (CONFIDENTIAL) | Service-account client, token exchange enabled |
| `control_plane_admin` | Realm Role | Full administrative access to Control Plane |
| `control_plane_operator` | Realm Role | Operator-level access to Control Plane |
| `manager`, `viewer` | Client Roles | Scoped to both `control-plane-web-core` and `control-plane-backend-core` |
| `control_plane_admin` | Group (legacy) | Mapped to `control_plane_admin` realm role |
| `control_plane_operator` | Group (legacy) | Mapped to `control_plane_operator` realm role |
| `control_plane-cp_admin` | Group (RIAI-9167) | Generic group without realm role; enabled when `enable_granular_env_access = true` |
| `control_plane-cp_operator` | Group (RIAI-9167) | Generic group without realm role |
| Protocol Mappers | Groups, realm roles, username, email | Attached to `control-plane-web-core` |
| IDP Mappers | OIDC group mappers | External-IDP group sync; enabled when `enable_oidc_role_mappers = true` |

### AWS

| Resource | Purpose |
|----------|---------|
| SSM parameters (Keycloak) | Client IDs, client secret, realm, URL, external URL |
| SSM parameters (Databases) | Per-database user, password, name |

> Control Plane creates no EC2/ECS/IAM resources beyond SSM storage. All runtime infrastructure (pods, services) is deployed via the application pipeline using these SSM values.

### Kubernetes

| Resource | Purpose |
|----------|---------|
| `kubernetes_namespace.controlplane_db` | Namespace for Aurora DB init jobs |
| `kubectl_manifest` — ConfigMap | SQL init script (one per database in `controlplane_databases`) |
| `kubectl_manifest` — Secret | Base64-encoded PostgreSQL admin credentials |
| `kubectl_manifest` — Job | Database init job; creates DB, user, schema, and grants |

---

## SSM Parameters Written

| Path | Content |
|------|---------|
| `/<env>/riai/control_plane/client_id` | Keycloak client ID of `control-plane-web-core` |
| `/<env>/riai/control_plane/backend_client_id` | Keycloak client ID of `control-plane-backend-core` |
| `/<env>/riai/control_plane/backend_client_secret` | Keycloak client secret (SecureString) |
| `/<env>/riai/control_plane/keycloak_realm` | Realm name |
| `/<env>/riai/control_plane/keycloak_url` | Keycloak external URL |
| `/<env>/riai/control_plane/external_url` | Control Plane application URL |
| `/<env>/riai/control_plane/db/<name>/user` | DB user |
| `/<env>/riai/control_plane/db/<name>/password` | DB password (SecureString) |
| `/<env>/riai/control_plane/db/<name>/database` | DB name |

---

## Configuration

### Feature Flags

| Variable | Default | Description |
|----------|---------|-------------|
| `enable_oidc_role_mappers` | `true` | Create external-IDP group mappers in Keycloak |
| `enable_granular_env_access` | `false` | Create new generic groups (RIAI-9167 pattern) |

### Key Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `pkce_code_challenge_method` | `S256` | PKCE method for `control-plane-web-core` (`S256` or `""` to disable) |
| `controlplane_db_namespace` | `controlplane-db` | Kubernetes namespace for DB init jobs |
| `controlplane_databases` | `{}` | Map of Aurora databases to initialise |
| `keycloak_default_group_mode` | `permissive` | Controls which roles are pre-assigned to the default RIAI group |

---

## Dependencies

| Dependency | Source | How it is consumed |
|------------|--------|--------------------|
| Aurora endpoint, admin credentials | Aurora pipeline | Required for database init jobs |
| `control-plane-opa-manager` Keycloak role | SecGov pipeline | Looked up via `data "keycloak_role"` |
| `workspace-admin` Keycloak role | SecGov pipeline | Looked up via `data "keycloak_role"` |
| `authorized_<oidc_alias>` realm role | Keycloak pipeline | Only when `enable_granular_env_access = true` |
