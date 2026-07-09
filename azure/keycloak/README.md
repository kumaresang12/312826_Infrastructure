# Keycloak Module (Azure)

Deploys **Keycloak** (identity & access management) onto the existing AKS cluster, backed by Azure Database for PostgreSQL Flexible Server, and fronted by the Application Gateway via AGIC. It also manages the realm, RBAC roles/groups, the external Microsoft (Entra) OIDC identity provider, and the first-broker-login authentication flows using the `keycloak/keycloak` provider.

This is the Azure port of `aws/keycloak`. The realm/RBAC/OIDC logic (`keycloak-setup.tf`) is cloud-agnostic and unchanged; only the platform plumbing (cluster access, database TLS, ingress, handover) was adapted.

## Scope (confirmed)

- Runs on the AKS cluster + PostgreSQL Flexible Server provisioned by `azure/foundation` and `azure/aurora`.
- Creates no new regional Azure infrastructure — only Kubernetes objects (namespace, ConfigMaps, Secret, Service, Deployment, Ingress) and Key Vault handover secrets.
- Realm import, roles (`admin`/`developer`/`viewer`), groups, and the external OIDC provider are managed identically to AWS.

## What it creates

- **Kubernetes**: `keycloak` namespace; `keycloak-config` / `keycloak-realm-config` ConfigMaps; `keycloak-secret` Secret; `keycloak` Service (ClusterIP); Keycloak Deployment (`quay.io/keycloak/keycloak:26.5.0`) with a `postgres:15-alpine` init-container that creates the `keycloak` database; an **AGIC Ingress** routing the Application Gateway to the service at path `/keycloak`.
- **Keycloak (provider)**: realm `riai-sec`, user-profile, authentication flows, external Microsoft OIDC identity provider + attribute importers, realm roles, default roles, and groups with role bindings.
- **Key Vault handover**: endpoint/host/port, external & realm URLs, realm metadata, `oidc_provider`/`pkce_enabled`, and the full set of OIDC endpoint URLs for downstream services.

## AWS ↔ Azure mapping

| AWS | Azure |
| --- | --- |
| EKS (Helm/kubectl over EKS API) | AKS data plane via `kube_admin_config` (kubelogin optional) |
| Aurora PostgreSQL | Azure Database for PostgreSQL Flexible Server (TLS enforced → `sslmode=require`) |
| ALB target group + listener rule + ASG attachment | **AGIC Ingress** (`azure/application-gateway`) |
| ACM cert on ALB listener | `appgw-ssl-certificate` annotation (`APPGW_SSL_CERT_NAME`) |
| `Service type: NodePort` | `Service type: ClusterIP` (AGIC routes to pod IPs) |
| SSM Parameter Store handover (`/${env}/riai/keycloak/*`) | Key Vault secrets (`${env}-${client_id}-keycloak-*`) |
| `eks-ip-whitelist` action | `azure-aks-ip-whitelist` action (guarded) |
| `aws-region` | `location` (accepted for parity; unused) |

## Design decisions

1. **AKS data-plane auth** — the providers use the admin (client-cert) kubeconfig (`aks_use_admin_config = true`), which works while the foundation cluster keeps local accounts enabled. Set `aks_use_admin_config = false` to switch to `kubelogin` (Entra) once local accounts are disabled.
2. **PostgreSQL TLS** — Flexible Server enforces `require_secure_transport`, so `KC_DB_URL` carries `?sslmode=require` and the init-container sets `PGSSLMODE=require`.
3. **Ingress** — a single AGIC Ingress replaces the AWS ALB wiring. With no `appgw_ssl_cert_name`, routing is HTTP-only; set it to the name of an SSL certificate **registered on the Application Gateway** to terminate TLS. The gateway cert can be a direct PFX upload or a Key Vault-backed reference (the annotation never reads Key Vault directly, and the current foundation gateway has no KV-cert wiring yet — see the deployment guide's *TLS certificate* section). Toggle with `enable_ingress`.
4. **Database bootstrap** — the Postgres init-container creates the `keycloak` database (kept from AWS).
5. **Domain** — unlike AWS, `azure/foundation` does not publish a domain, so `domain_name` is supplied as a variable (workflow `vars.DOMAIN_NAME`). URLs follow `https://{environment_name}.{domain_name}/keycloak`.

## Handover

Reads (from `azure/foundation` + `azure/aurora`):

- `${env}-${client_id}-aks-cluster-name`, `...-aks-resource-group`
- `${env}-${client_id}-postgres-host`, `...-postgres-database-name`, `...-postgres-administrator-login`

Publishes (consumed by temporal, opa, products, ...):

- `${env}-${client_id}-keycloak-namespace` / `-host` / `-port` / `-endpoint`
- `${env}-${client_id}-keycloak-external-url` / `-realm-url` (when a domain is resolved)
- `${env}-${client_id}-keycloak-realm-name` / `-realm-display-name`
- `${env}-${client_id}-keycloak-oidc-provider` / `-pkce-enabled`
- `${env}-${client_id}-keycloak-oidc-issuer-url` / `-auth-url` / `-token-url` / `-jwks-url` / `-logout-url`
- `${env}-${client_id}-keycloak-administrator-user` (rotation-safe, `ignore_changes`)

## Quick Start

### Prerequisites

- `azure/foundation` and `azure/aurora` applied for the target environment (handover secrets present).
- OpenTofu ≥ 1.0, and `kubelogin` only if `aks_use_admin_config = false`.

### Run

```bash
cd azure/keycloak
cp terraform.tfvars.example terraform.tfvars   # edit values
tofu init \
  -backend-config="resource_group_name=<state-rg>" \
  -backend-config="storage_account_name=<state-sa>" \
  -backend-config="container_name=<state-container>" \
  -backend-config="key=keycloak_<environment>.tfstate"
tofu plan  -var-file=tfvars/base.tfvars -var-file=tfvars/sandbox.tfvars
tofu apply -var-file=tfvars/base.tfvars -var-file=tfvars/sandbox.tfvars
```

Secrets (`postgresql_password`, `keycloak_admin_password`, `oidc_identity_provider_client_secret`, `smtp_password`) are best provided via `TF_VAR_*` environment variables rather than `terraform.tfvars`.

### After apply

```bash
kubectl -n keycloak get pods,svc,ingress
# Keycloak: https://<environment>.<domain_name>/keycloak
```

## GitHub Actions / Workflow configuration

Deploy via **`.github/workflows/ot_keycloak_azure_deployment.yml`** (`workflow_dispatch` or `workflow_call`, with `environment` + `stage` = `plan`/`apply`/`destroy`). It mirrors the foundation workflow and adds Keycloak-specific secret validation, the AKS data-plane access steps, and the guarded `azure-aks-ip-whitelist` wrap.

Configure these under the GitHub **Environment** matching the target (e.g. `devops03`):

### Repository / Environment **Variables** (`vars`)

| Variable | Purpose |
| --- | --- |
| `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` | OIDC federated auth |
| `CLIENT_ID` | Handover prefix + naming (e.g. `riai`) |
| `ENVIRONMENT_TYPE` | Selects the tfvars profile (`sandbox`/`production`) |
| `LOCATION` | Azure region (parity var) |
| `PRODUCT`, `OWNER`, `MANAGED_BY` | Tagging |
| `KEY_VAULT_NAME`, `KEY_VAULT_RESOURCE_GROUP_NAME` | Handover Key Vault |
| `ACCOUNT_TYPE_UPPER` | Resolves the `OT_BACKEND_*` state-backend vars |
| `OT_BACKEND_STORAGE_ACCOUNT_<TYPE>`, `OT_BACKEND_CONTAINER_<TYPE>`, `OT_BACKEND_RG_<TYPE>` | State backend |
| `DOMAIN_NAME` | Base domain for URL construction (required for realm/ingress TLS) |
| `CLIENT_ALIAS`, `CLIENT_DISPLAY_NAME` | Realm client alias / display name (alias defaults to `environment`) |
| `SSO_OIDC_PROVIDER_ID`, `OIDC_IDENTITY_PROVIDER_CLIENT_ID` | External Microsoft OIDC provider |
| `ENABLE_INGRESS`, `APPGW_SSL_CERT_NAME` | AGIC ingress + TLS cert name (empty ⇒ HTTP) |
| `AKS_USE_ADMIN_CONFIG` | `false` ⇒ use kubelogin (installs CLI) |
| `AKS_API_AUTHORIZED_IP_RANGES` | If set, the runner IP is whitelisted around plan/apply |
| `SMTP_HOST`, `SMTP_PORT`, `SMTP_FROM`, `SMTP_USER` | Optional email config |

### Environment **Secrets** (`secrets`)

| Secret | Maps to |
| --- | --- |
| `POSTGRES_ADMIN_PASSWORD` | `postgresql_password` |
| `KEYCLOAK_ADMIN_PASSWORD` | `keycloak_admin_password` |
| `OIDC_IDENTITY_PROVIDER_CLIENT_SECRET` | `oidc_identity_provider_client_secret` |
| `SMTP_PASSWORD` | `smtp_password` (optional) |

> The workflow passes secrets via `-var` so they are baked into the saved plan that the apply job consumes. The `azure-aks-ip-whitelist` step only runs when `AKS_API_AUTHORIZED_IP_RANGES` is set; it adds the runner IP for plan/apply and restores the configured baseline afterwards.

## Master orchestrator

`ot_riai_all_azure.yml` calls this workflow as the `keycloak` job after `foundation`, `aurora`, and the DNS approval gate, controlled by the `deploy_keycloak` input.

## Inputs (highlights)

`environment_name`, `client_id`, `key_vault_name`, `key_vault_resource_group_name`, `domain_name`, `client_alias`, `aks_use_admin_config`, `enable_ingress`, `appgw_ssl_cert_name`, `keycloak_admin_password` (sensitive), `postgresql_password` (sensitive), `oidc_identity_provider_client_secret` (sensitive). See `variables.tf`.

## Outputs (highlights)

`namespace`, `keycloak_endpoint`, `keycloak_host`, `keycloak_port`, `keycloak_external_url`, `keycloak_realm_url`, `keycloak_realm`, `ingress_enabled`, `handover_secret_prefix`. See `outputs.tf`.
