# keycloak-tenant

Terraform sub-module that provisions a complete Keycloak tenant for testing. It creates a realm, four OIDC clients, eleven client roles, six test users, user-to-role assignments, hardcoded region-claim protocol mappers, and On-Behalf-Of (OBO) client scope mappings.

This mirrors the Bruno collection `00-SetupKeycloak/Tenant_X` (steps `02-RealmCreation` through `09-ClientRoleScope`).

---

## Resources created

| Resource | Description |
|---|---|
| `keycloak_realm` | Tenant realm |
| `keycloak_openid_client` × 4 | `marketplace-backend-core`, `marketplace-web-core`, `canvas-backend-core`, `canvas-web-core` |
| `keycloak_role` × 11 | Client roles across the four clients |
| `keycloak_user` × 6 | One test user per role archetype |
| `keycloak_user_roles` × 6 | Role assignments per user |
| `null_resource` × 4 | Region-claim mappers and OBO scope mappings via Keycloak Admin REST API (local-exec) |

### OIDC clients

| Client ID | Type | Flows | Authorization services |
|---|---|---|---|
| `marketplace-backend-core` | CONFIDENTIAL | Service accounts only | Enabled (ENFORCING / UNANIMOUS) |
| `marketplace-web-core` | CONFIDENTIAL | Standard flow + direct access grants + service accounts | — |
| `canvas-backend-core` | CONFIDENTIAL | Service accounts only | Enabled (ENFORCING / UNANIMOUS) |
| `canvas-web-core` | CONFIDENTIAL | Standard flow + direct access grants + service accounts | — |

### Client roles

| Client | Roles |
|---|---|
| `marketplace-web-core` | `admin`, `user`, `contributor`, `invalid` |
| `marketplace-backend-core` | `admin`, `user`, `contributor` |
| `canvas-web-core` | `manager`, `viewer` |
| `canvas-backend-core` | `manager`, `viewer` |

> The `invalid` role on `marketplace-web-core` has no OPA policy coverage and is used to verify authorization denial.

### Test users and role assignments

| Username | MWC roles | MBC roles | CWC roles | CBC roles |
|---|---|---|---|---|
| `test-admin` | `admin` | `admin` | — | — |
| `test-user` | `user` | `user` | — | — |
| `test-manager` | — | `admin`, `user` | `manager`, `viewer` | `manager`, `viewer` |
| `test-viewer` | — | `user` | `viewer` | `viewer` |
| `test-invalid` | `invalid` | — | — | — |
| `test-contributor` | `contributor` | `contributor` | — | — |

### Region-claim protocol mappers (local-exec)

A hardcoded `region` claim is added to tokens issued by the two web clients (`marketplace-web-core`, `canvas-web-core`) via the Keycloak Admin REST API. The keycloak provider v5 does not support inline `protocol_mappers` blocks, so `local-exec` is used instead. HTTP `409` (mapper already exists) is treated as success for idempotency.

### OBO client scope mappings (local-exec)

| Scope mapping | Purpose |
|---|---|
| MBC roles (`admin`, `user`) → CBC scope | CBC tokens carry the user's MBC roles for OBO token exchange |
| CBC roles (`manager`, `viewer`) → CWC scope | CWC tokens carry the user's CBC roles for OBO token exchange |

The keycloak provider v5 does not expose a native resource for the `/clients/{id}/scope-mappings/clients/{otherId}` API, so these are applied via `local-exec`.

---

## Requirements

| Name | Version |
|---|---|
| Terraform | `>= 1.0.0` |
| [keycloak/keycloak](https://registry.terraform.io/providers/keycloak/keycloak/latest) | `~> 5.0` |
| [hashicorp/null](https://registry.terraform.io/providers/hashicorp/null/latest) | `~> 3.0` |

The `local-exec` provisioners also require `curl` and `jq` to be available in the execution environment.

---

## Usage

```hcl
module "keycloak_tenant_a" {
  source = "./modules/keycloak-tenant"

  realm_name  = "tenant_a"
  region      = "us-east-1"
  keycloak_url = "https://env.example.com/keycloak"

  users_password          = var.users_password
  keycloak_admin_password = var.keycloak_admin_password
}
```

Sensitive variables should be supplied via environment variables to avoid storing secrets in state or shell history:

```bash
export TF_VAR_users_password="<password>"
export TF_VAR_keycloak_admin_password="<admin-password>"
```

---

## Variables

| Name | Description | Type | Default | Required |
|---|---|---|---|---|
| `realm_name` | Name of the Keycloak realm to create | `string` | `"tenant_a"` | no |
| `region` | AWS region injected as a hardcoded `region` claim in web client tokens | `string` | — | **yes** |
| `marketplace_backend_core_client_id` | Client ID for Marketplace Backend Core | `string` | `"marketplace-backend-core"` | no |
| `marketplace_web_core_client_id` | Client ID for Marketplace Web Core | `string` | `"marketplace-web-core"` | no |
| `canvas_backend_core_client_id` | Client ID for Canvas Backend Core | `string` | `"canvas-backend-core"` | no |
| `canvas_web_core_client_id` | Client ID for Canvas Web Core | `string` | `"canvas-web-core"` | no |
| `admin_username` | Username for the admin test user | `string` | `"test-admin"` | no |
| `user_username` | Username for the user test user | `string` | `"test-user"` | no |
| `manager_username` | Username for the manager test user | `string` | `"test-manager"` | no |
| `viewer_username` | Username for the viewer test user | `string` | `"test-viewer"` | no |
| `invalid_username` | Username for the invalid test user (denial test) | `string` | `"test-invalid"` | no |
| `contributor_username` | Username for the contributor test user | `string` | `"test-contributor"` | no |
| `users_password` | Password assigned to all six test users | `string` (sensitive) | — | **yes** |
| `keycloak_url` | Keycloak external base URL | `string` | — | **yes** |
| `keycloak_admin_user` | Keycloak admin username | `string` | `"admin"` | no |
| `keycloak_admin_password` | Keycloak admin password (passed as env var to local-exec) | `string` (sensitive) | — | **yes** |

---

## Outputs

| Name | Description |
|---|---|
| `realm_name` | Name of the created Keycloak realm |
| `realm_id` | Internal Keycloak ID of the created realm |
| `marketplace_backend_core_client_id` | Client ID of `marketplace-backend-core` |
| `marketplace_web_core_client_id` | Client ID of `marketplace-web-core` |
| `canvas_backend_core_client_id` | Client ID of `canvas-backend-core` |
| `canvas_web_core_client_id` | Client ID of `canvas-web-core` |

---

## Security notes

- `users_password` and `keycloak_admin_password` are marked `sensitive = true` in Terraform and will be redacted from plan/apply output.
- The admin password is passed to `local-exec` provisioners via the `KC_ADMIN_PASSWORD` environment variable rather than interpolated into the command string, preventing exposure in the process list.
- `full_scope_allowed = false` is set on all clients to restrict token scope to explicitly assigned roles only.
