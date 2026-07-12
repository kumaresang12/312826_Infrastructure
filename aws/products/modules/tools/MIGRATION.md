# Tools Module Migration Guide

> Scope: Move the Tools component from the flat layout under
> `aws/products/tools.tf`, `aws/products/tools-db.tf`, and
> `aws/products/tools-config/` into the dedicated child module at
> `aws/products/modules/tools/`, so it follows the same pattern as
> `canvas`, `enterprise-memory`, `integration-hub`, etc.

This document describes the **exact additions / modifications** required in
each file under `aws/products/` (parent) and `aws/products/modules/tools/`
(child) to safely cut over without recreating live infrastructure.

> The `*.tf` files are intentionally **not modified** by this guide. Treat the
> steps below as a prescriptive checklist for the implementer.

---

## 1. High-level summary

Reference module to mirror: [`aws/products/modules/enterprise-memory/`](../enterprise-memory).

| Concern | Today (flat) | After migration (module) |
|---|---|---|
| Keycloak roles/groups/mappers/clients | `aws/products/tools.tf` | `aws/products/modules/tools/main.tf` |
| Aurora DB init (namespace, secrets, jobs, SSM params) | `aws/products/tools-db.tf` | `aws/products/modules/tools/tools-db.tf` |
| K8s manifest templates | `aws/products/tools-config/*.yaml` | `aws/products/modules/tools/tools-config/*.yaml` *(already created)* |
| Module instantiation | inline (no `module "tools"`) | `module "tools"` block in `aws/products/main.tf` |
| Tools-specific outputs | `aws/products/outputs.tf` directly references in-root resources | `aws/products/outputs.tf` references `module.tools[0].*` |
| Tools-specific inputs | declared in `aws/products/variables.tf` | retained in `aws/products/variables.tf`, **plus** mirrored in `modules/tools/variables.tf` |

The child module skeleton (`main.tf`, `variables.tf`, `outputs.tf`,
`versions.tf`, `tools-config/*.yaml`) is already in place. The actions below
finish the migration.

---

## 2. Pre-migration checklist

1. Take a fresh `terraform state pull > tools-pre-migration.tfstate` from each
   environment workspace before touching anything.
2. Run `terraform plan` and confirm the baseline is clean (no drift).
3. Decide a single PR boundary:
   - PR A (this scaffold) — module folder + manifests created, nothing wired.
     **Plan output: no changes.**
   - PR B — add `moved {}` blocks + module call. **Plan output must be
     "0 to add, 0 to change, 0 to destroy"** for every existing tools
     resource. Anything else means a `moved` address is wrong.
4. Identify all environments that currently set `enable_tools = true` and
   verify each has a populated `tools_databases` map.

---

## 3. Files to ADD (new) under `aws/products/modules/tools/`

These already exist as scaffolds; the **content** must be filled in by
copying — not deleting — from the corresponding parent files.

### 3.1 `modules/tools/main.tf`

Replace the placeholder with the full content of
`aws/products/tools.tf`, applying these mechanical edits:

- Remove the `count = var.enable_tools ? 1 : 0` from every resource (the
  parent will gate the whole module via `count` on the `module` block, the
  same way `module "enterprise_memory"` is gated). Update all
  `keycloak_*[0].id` / `[0].client_id` / `[0].client_secret` references to
  drop the `[0]` index since the resources no longer use `count`.
- Replace `local.keycloak_realm_name` with `var.keycloak_realm_name`.
- Replace `local.keycloak_enable_oidc_mappers` with
  `var.enable_oidc_role_mappers`.
- Replace `local.ssm_prefix` with a module-local equivalent:

  ```hcl
  locals {
    ssm_prefix = "/${var.environment_name}/riai"
  }
  ```

- Replace `local.common_tags` on `aws_ssm_parameter.*` with
  `local.module_tags` (already declared in the scaffold).
- Hard-code `"tools-backend-core"` only if you want to keep current
  behaviour; otherwise switch to `var.keycloak_client_id_backend` (already
  declared as a variable in the scaffold) for parity with
  `enterprise-memory`.

### 3.2 `modules/tools/tools-db.tf` (new file to add)

Copy the full content of `aws/products/tools-db.tf` and apply:

- Remove every `var.enable_tools ?` gate (module-level `count` handles it).
  This means:
  - `random_password.tools_db_passwords.for_each` becomes
    `{ for k, v in var.tools_databases : k => v if try(v.db_password, "") == "" }`.
  - `local.tools_databases_resolved` loses its `var.enable_tools ? … : {}`
    wrapper.
  - `kubernetes_db_namespace.tools`, `kubectl_manifest.tools_db_admin_secret`,
    `null_resource.wait_for_tools_db_init` all drop their `count`.
  - All `kubernetes_db_namespace.tools[0].metadata[0].name` references become
    `kubernetes_db_namespace.tools.metadata[0].name`.
- Replace `local.aurora_endpoint` with `var.aurora_endpoint` (already a
  declared variable in the scaffold).
- Replace `local.ssm_prefix` with the module-local `local.ssm_prefix`
  declared in `main.tf` (see 3.1).
- Replace `local.tools_tags` with `local.module_tags` from
  `modules/tools/main.tf` (or keep a `tools_tags` local — your choice, but
  align with `enterprise-memory` which uses `module_tags`).
- The `templatefile()` paths (`${path.module}/tools-config/...`) stay
  as-is — `path.module` will now resolve to
  `aws/products/modules/tools/`, which already contains the matching
  `tools-config/*.yaml` files.

### 3.3 `modules/tools/variables.tf`

Already declared in the scaffold. Verify these match what `tools.tf` /
`tools-db.tf` consume. The scaffold already covers:
`environment_name`, `environment_type`, `aws_region`, `enable_tools`*,
`keycloak_realm_name`, `keycloak_external_url`, `keycloak_name_prefix`,
`keycloak_name_env_code`, `oidc_identity_provider_alias`,
`oidc_identity_provider_mapper_sync_mode`, `enable_oidc_role_mappers`,
`keycloak_client_id`, `keycloak_client_id_backend`, `domain_name`,
`tools_path`, `environment_base_url`, `tools_databases`, `aurora_endpoint`,
`postgresql_admin_user`, `postgresql_admin_password`, `postgresql_port`,
`postgresql_ssl_mode`, `db_init_image`, `db_init_job_ttl_seconds`,
`tools_db_namespace`, `tags`.

\* `enable_tools` inside the module becomes redundant once the parent gates
the module with `count`. You may drop it from `modules/tools/variables.tf`
to mirror `enterprise-memory`. If you keep it, default it to `true` and do
not reference it inside the module.

### 3.4 `modules/tools/outputs.tf`

Add outputs that mirror what `aws/products/outputs.tf` currently exposes
for tools. Minimum surface (matching today’s parent outputs):

```hcl
output "tools_db_namespace" {
  description = "Kubernetes namespace where Tools DB is deployed"
  value       = kubernetes_db_namespace.tools.metadata[0].name
}

output "ssm_tools_db_name_paths" {
  value = { for k, v in aws_ssm_parameter.tools_db_name : k => v.name }
}

output "ssm_tools_db_user_paths" {
  value = { for k, v in aws_ssm_parameter.tools_db_user : k => v.name }
}

output "ssm_tools_db_password_paths" {
  value     = { for k, v in aws_ssm_parameter.tools_db_password : k => v.name }
  sensitive = true
}

output "tools_database_host" {
  value     = var.aurora_endpoint
  sensitive = true
}

output "tools_database_port" {
  value = var.postgresql_port
}

output "ssm_tools_backend_client_id_path" {
  value = aws_ssm_parameter.tools_backend_client_id.name
}

output "ssm_tools_backend_client_secret_path" {
  value = aws_ssm_parameter.tools_backend_client_secret.name
}

output "keycloak_backend_client_id" {
  value = keycloak_openid_client.tools_backend.client_id
}
```

### 3.5 `modules/tools/versions.tf`

Already correct — providers match `enterprise-memory`.

### 3.6 `modules/tools/tools-config/*.yaml`

Already created. No changes required.

---

## 4. Files to MODIFY in `aws/products/` (parent)

### 4.1 `aws/products/main.tf` — ADD a `module "tools"` block

Insert next to the other product modules (after `module "enterprise_memory"`
is fine). Mirror the `enterprise_memory` invocation:

```hcl
# =============================================================================
# Tools Module
# =============================================================================
module "tools" {
  source = "./modules/tools"
  count  = var.enable_tools ? 1 : 0

  environment_name = var.environment_name
  environment_type = var.environment_type
  aws_region       = var.aws_region

  keycloak_realm_name                     = local.keycloak_realm_name
  keycloak_external_url                   = local.keycloak_external_url
  keycloak_name_prefix                    = var.keycloak_name_prefix
  keycloak_name_env_code                  = var.keycloak_name_env_code
  oidc_identity_provider_alias            = var.oidc_identity_provider_alias
  oidc_identity_provider_mapper_sync_mode = var.oidc_identity_provider_mapper_sync_mode
  enable_oidc_role_mappers                = local.keycloak_enable_oidc_mappers

  domain_name          = var.domain_name
  tools_path           = var.tools_path           # add to root variables (see 4.2)
  environment_base_url = local.environment_base_url

  tools_db_namespace = var.tools_db_namespace
  tools_databases = var.tools_databases

  aurora_endpoint           = local.aurora_endpoint
  postgresql_admin_user     = var.postgresql_admin_user
  postgresql_admin_password = var.postgresql_admin_password
  postgresql_port           = var.postgresql_port
  postgresql_ssl_mode       = var.postgresql_ssl_mode

  db_init_image           = var.db_init_image
  db_init_job_ttl_seconds = var.db_init_job_ttl_seconds

  tags = local.common_tags
}
```

### 4.2 `aws/products/variables.tf` — verify, do not duplicate

These tools-specific root-level variables already exist and **must remain**
(the parent still receives them from tfvars and forwards them to the
module): `enable_tools`, `tools_db_namespace`, `tools_databases`. Add
`tools_path` if you want a configurable URL path (mirrors
`enterprise_memory_path`); otherwise drop the `tools_path` line from 4.1
and let the module default apply.

No deletions here in the same PR — the existing variables continue to be
consumed, just by `module.tools` instead of by root resources.

### 4.3 `aws/products/locals.tf` — leave as-is

`local.aurora_endpoint`, `local.keycloak_realm_name`,
`local.keycloak_external_url`, `local.keycloak_enable_oidc_mappers`,
`local.environment_base_url`, `local.ssm_prefix`, `local.common_tags` are
all still consumed by other modules. No changes required.

### 4.4 `aws/products/versions.tf` — leave as-is

Provider versions remain at the root.

### 4.5 `aws/products/outputs.tf` — REWIRE the tools outputs

The block currently labelled `# Tools Aurora Database Outputs` (around
line 352) directly references the in-root resources
(`kubernetes_db_namespace.tools[0]`, `aws_ssm_parameter.tools_db_*`). After
the resources move into the module, change each value to read from the
module:

```hcl
output "tools_db_namespace" {
  description = "Kubernetes namespace where Tools DB is deployed"
  value       = var.enable_tools ? module.tools[0].tools_db_namespace : null
}

output "tools_database_names" {
  description = "SSM parameter paths for Tools database names"
  value       = var.enable_tools ? module.tools[0].ssm_tools_db_name_paths : null
}

output "tools_database_host" {
  description = "Tools database host (Aurora endpoint)"
  value       = var.enable_tools ? module.tools[0].tools_database_host : null
  sensitive   = true
}

output "tools_database_port" {
  description = "Tools database port"
  value       = var.enable_tools ? module.tools[0].tools_database_port : null
}

output "tools_database_users" {
  description = "SSM parameter paths for Tools database usernames"
  value       = var.enable_tools ? module.tools[0].ssm_tools_db_user_paths : null
}

output "tools_database_passwords" {
  description = "SSM parameter paths for Tools database passwords"
  value       = var.enable_tools ? module.tools[0].ssm_tools_db_password_paths : null
  sensitive   = true
}
```

Optional: also add `tools_backend_client_id_ssm`,
`tools_backend_client_secret_ssm` outputs to expose the new module
outputs.

### 4.6 `aws/products/ssm-inputs.tf` — leave as-is

Line 93 references `var.enable_tools` in a `count` expression that gates a
shared SSM input lookup. The variable still exists at root, so no change
is needed.

---

## 5. Files to DELETE from `aws/products/` (only after PR B plan is clean)

Do these in the **same PR** as the `module "tools"` instantiation and the
`moved {}` blocks (see §6). Deleting them earlier breaks the build;
deleting them later leaves duplicate resource addresses.

- `aws/products/tools.tf`
- `aws/products/tools-db.tf`
- `aws/products/tools-config/tools-db-admin-secret.yaml`
- `aws/products/tools-config/tools-db-init-job.yaml`
- `aws/products/tools-config/tools-db-init-script.yaml`
- `aws/products/tools-config/` (empty folder)

---

## 6. State migration — `moved {}` blocks (REQUIRED)

To avoid `terraform destroy` + `terraform apply` of every existing tools
resource, add a single file `aws/products/modules/tools/moved.tf` (or place
the blocks in `aws/products/main.tf` next to the module call — Terraform
accepts both). Each `moved` block translates the **old root address** into
the **new module address**.

> Resources currently use `count = var.enable_tools ? 1 : 0`. In the module
> they will not. The `[0]` index disappears on the right-hand side.

```hcl
# Keycloak: roles, groups, group_roles, idp mappers
moved { from = keycloak_role.tools_admin[0]                                    to = module.tools[0].keycloak_role.tools_admin }
moved { from = keycloak_group.tools_admin[0]                                   to = module.tools[0].keycloak_group.tools_admin }
moved { from = keycloak_group_roles.tools_admin[0]                             to = module.tools[0].keycloak_group_roles.tools_admin }
moved { from = keycloak_custom_identity_provider_mapper.tools_admin[0]         to = module.tools[0].keycloak_custom_identity_provider_mapper.tools_admin }
moved { from = keycloak_role.tools_executor[0]                                 to = module.tools[0].keycloak_role.tools_executor }
moved { from = keycloak_group.tools_executor[0]                                to = module.tools[0].keycloak_group.tools_executor }
moved { from = keycloak_group_roles.tools_executor[0]                          to = module.tools[0].keycloak_group_roles.tools_executor }
moved { from = keycloak_custom_identity_provider_mapper.tools_executor[0]      to = module.tools[0].keycloak_custom_identity_provider_mapper.tools_executor }

# Keycloak backend client + client roles
moved { from = keycloak_openid_client.tools_backend[0]                         to = module.tools[0].keycloak_openid_client.tools_backend }
moved { from = keycloak_role.tools_backend_manager[0]                          to = module.tools[0].keycloak_role.tools_backend_manager }
moved { from = keycloak_role.tools_backend_viewer[0]                           to = module.tools[0].keycloak_role.tools_backend_viewer }

# SSM (root → module)
moved { from = aws_ssm_parameter.tools_backend_client_id[0]                    to = module.tools[0].aws_ssm_parameter.tools_backend_client_id }
moved { from = aws_ssm_parameter.tools_backend_client_secret[0]                to = module.tools[0].aws_ssm_parameter.tools_backend_client_secret }

# DB plumbing
moved { from = kubernetes_db_namespace.tools[0]                                   to = module.tools[0].kubernetes_db_namespace.tools }
moved { from = kubectl_manifest.tools_db_admin_secret[0]                       to = module.tools[0].kubectl_manifest.tools_db_admin_secret }

# for_each-based resources keep their keys; only the address prefix changes
moved { from = random_password.tools_db_passwords                              to = module.tools[0].random_password.tools_db_passwords }
moved { from = kubectl_manifest.tools_db_init_script                           to = module.tools[0].kubectl_manifest.tools_db_init_script }
moved { from = kubectl_manifest.tools_db_init_job                              to = module.tools[0].kubectl_manifest.tools_db_init_job }
moved { from = null_resource.wait_for_tools_db_init                            to = module.tools[0].null_resource.wait_for_tools_db_init }
moved { from = aws_ssm_parameter.tools_db_user                                 to = module.tools[0].aws_ssm_parameter.tools_db_user }
moved { from = aws_ssm_parameter.tools_db_password                             to = module.tools[0].aws_ssm_parameter.tools_db_password }
moved { from = aws_ssm_parameter.tools_db_name                                 to = module.tools[0].aws_ssm_parameter.tools_db_name }
```

Notes:
- For environments where `enable_tools = false`, the `[0]` source addresses
  do not exist in state, so `terraform plan` simply ignores those `moved`
  entries. Safe to keep them all in one file.
- `moved {}` blocks may be deleted in a follow-up PR after every
  environment has been applied successfully.

---

## 7. Validation steps (per environment)

For each environment workspace (`dev01`, `devops01`, …, `prod01`):

1. `terraform init -upgrade`
2. `terraform validate`
3. `terraform plan -out=tools-migration.tfplan`
4. **Plan must show:**
   - 0 resources added
   - 0 resources changed
   - 0 resources destroyed
   - N "moved" notifications (one per `moved` block whose source exists in
     state)
5. `terraform apply tools-migration.tfplan`
6. Sanity-check:
   - `kubectl -n tools get jobs,secret,configmap` — names unchanged.
   - `aws ssm get-parameters-by-path --path /<env>/riai/tools` — paths
     unchanged.
   - Keycloak realm: roles, groups, mappers, `tools-backend-core` client,
     and its `manager`/`viewer` client roles all present, IDs unchanged.

---

## 8. Rollback

If PR B causes destroy actions in plan that cannot be explained by the
`moved` blocks:

1. **Do not apply.**
2. Revert PR B (keeps the scaffold from PR A in place — no resources
   change).
3. Re-diff the `from` / `to` addresses against the actual `terraform
   state list | grep -i tools` output and correct.

The scaffold in PR A is inert (the module is not called), so it carries
zero rollback risk.

---

## 9. Checklist (copy into PR description)

- [ ] `modules/tools/main.tf` populated from former `tools.tf` (counts
      removed, locals rewired)
- [ ] `modules/tools/tools-db.tf` populated from former `tools-db.tf`
      (counts removed, vars/locals rewired)
- [ ] `modules/tools/outputs.tf` exposes namespace + SSM path maps + Aurora
      host/port + backend client outputs
- [ ] `module "tools"` block added to `aws/products/main.tf`
- [ ] `aws/products/outputs.tf` tools block rewired through
      `module.tools[0].*`
- [ ] `moved {}` blocks added (one per old → new address)
- [ ] `aws/products/tools.tf`, `tools-db.tf`, `tools-config/` deleted
- [ ] `terraform plan` is **0/0/0** in every environment
- [ ] Applied to dev → devops → prod with sign-off at each tier
