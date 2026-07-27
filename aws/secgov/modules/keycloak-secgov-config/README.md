# keycloak-secgov-config — SecGov Keycloak Configuration

> **Parent module:** `aws/secgov/`  
> **Feature flag:** `enable_secgov_realm`

## What this module does

This sub-module extends the **existing `riai-sec` Keycloak realm** (display name: _RIAI Security_) with the resources required by the SecGov Control Plane and Evidence API.

It does **not** create or destroy the realm itself — the realm is owned by the Keycloak pipeline. This module only adds application-level resources on top of it.

### Resources created

| Resource | Type | Description |
|----------|------|-------------|
| `sec-gov-control-plane-backend-core` | OIDC Client | Confidential M2M client for the SecGov Control Plane backend |
| `tenant-admin` | Client Role | Full control over tenant resources |
| `audit-viewer` | Client Role | Read-only access to audit events and decision logs |
| `security-admin` | Client Role | Manages security policies and governance controls |
| `platform-admin` | Client Role | Platform-level administration across all tenants  |
| `tenant-policy-manager` | Client Role | Manages tenant-level policies and governance configurations  |
| `tenant-developer` | Client Role | Developer access within a tenant scope  |
| `Admin` | Realm Group | Assigned `tenant-admin` + `security-admin` + `platform-admin` |
| `Tenant Admin` | Realm Group | Assigned `tenant-admin` + `tenant-policy-manager` |
| `Security Admin` | Realm Group | Assigned `security-admin` |
| `Viewer` | Realm Group | Assigned `audit-viewer` |
| `Tenant Manager` | Realm Group | Assigned `tenant-policy-manager`  |
| `Developer` | Realm Group | Assigned `tenant-developer`  |

### Group → Role assignments

| Group | Roles |
|-------|-------|
| Admin | `tenant-admin`, `security-admin`, `platform-admin` |
| Tenant Admin | `tenant-admin`, `tenant-policy-manager` |
| Security Admin | `security-admin` |
| Viewer | `audit-viewer` |
| Tenant Manager | `tenant-policy-manager` |
| Developer | `tenant-developer` |

---

## OIDC Client configuration

The `sec-gov-control-plane-backend-core` client is configured as a **CONFIDENTIAL service-account client**:

- All interactive flows disabled (`standard_flow`, `implicit_flow`, `direct_access_grants`)
- `service_accounts_enabled = true` — supports Client Credentials Grant (M2M)
- `authorization` block intentionally **omitted** — authorization is enforced by OPA, not Keycloak-side policies. Omitting it prevents Keycloak from auto-generating the `uma_protection` role and the UMA Protection API overhead.
- `full_scope_allowed = false` — token claims are limited to explicitly mapped scopes

The client secret is written to SSM Parameter Store as a `SecureString` at:

```
/{env}/riai/secgov/keycloak_client_secret
```

---

## Prerequisites

1. The **Keycloak pipeline** (`ot_keycloak_aws_deployment.yml`) must have been applied so that:
   - The `riai-sec` realm exists in Keycloak
   - `/{env}/riai/keycloak/external_url` and `/{env}/riai/keycloak/admin_user` are in SSM
2. The `KEYCLOAK_ADMIN_PASSWORD` secret must be set in the GitHub Environment for the target environment.

---

## How to enable

Set the feature flag in the environment tfvars (already enabled for sandbox and development):

```hcl
# tfvars/sandbox.tfvars or tfvars/development.tfvars
enable_secgov_realm = true
```

The parent module (`aws/secgov/main.tf`) instantiates this sub-module when the flag is `true`:

```hcl
module "keycloak_realm" {
  count  = var.enable_secgov_realm ? 1 : 0
  source = "./modules/keycloak-secgov-config"

  realm_name                    = var.secgov_realm_name        # default: "riai-sec"
  secgov_backend_core_client_id = var.secgov_backend_core_client_id  # default: "sec-gov-control-plane-backend-core"
}
```

---

## SSM outputs published

All parameters are written under `/{env}/riai/secgov/`:

| SSM Parameter | Type | Description |
|---------------|------|-------------|
| `keycloak_secgov_realm_name` | String | Realm name (`riai-sec`) |
| `keycloak_client_id` | String | Client ID for the backend service |
| `keycloak_client_secret` | SecureString | Client secret for M2M authentication |
| `keycloak_secgov_issuer_url` | String | OIDC issuer URL for JWT validation |

The issuer URL follows the pattern:

```
{keycloak_external_url}/realms/riai-sec
```

---

## Inputs

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `realm_name` | `string` | `"riai-sec"` | Name of the existing Keycloak realm to extend |
| `secgov_backend_core_client_id` | `string` | `"sec-gov-control-plane-backend-core"` | Client ID for the OIDC client |

## Outputs

| Output | Sensitive | Description |
|--------|-----------|-------------|
| `realm_name` | No | Name of the Keycloak realm (`riai-sec`) |
| `realm_id` | No | Internal Keycloak ID of the realm |
| `client_id` | No | Client ID of `sec-gov-control-plane-backend-core` |
| `client_secret` | **Yes** | Client secret — consumed by parent SSM output only |

---

## Security notes

- The `Admin` group grants the broadest access (`tenant-admin` + `security-admin`). Keep membership in this group strictly controlled.
- `client_secret` is marked `sensitive = true` and is never printed in plan/apply output. It is stored only in SSM `SecureString`.
- Authorization enforcement is delegated to OPA — Keycloak issues the token and stamps the roles; OPA decides whether the request is allowed.
- For devops/sandbox environments, test users per group can be created manually in the Keycloak UI for integration validation — they are not provisioned by this module.
