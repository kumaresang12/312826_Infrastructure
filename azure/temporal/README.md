# Temporal Module (Azure)

Deploys **Temporal** (durable workflow orchestration platform) onto the existing AKS cluster, backed by Azure Database for PostgreSQL Flexible Server, and fronted by the Application Gateway via AGIC. It also creates the Temporal OIDC client in Keycloak (Web UI SSO) using the `keycloak/keycloak` provider.

This is the Azure port of `aws/temporal`. The Keycloak client logic (`keycloak-client.tf`) is cloud-agnostic and unchanged; only the platform plumbing (cluster access, database TLS, ingress, handover) was adapted.

## Scope (confirmed)

- Runs on the AKS cluster + PostgreSQL Flexible Server provisioned by `azure/foundation` and `azure/aurora`, and depends on `azure/keycloak` for realm SSO.
- Creates no new regional Azure infrastructure — only Kubernetes objects (namespace, Helm release, Ingress) and Key Vault handover secrets.
- Temporal databases (`temporal`, `temporal_visibility`) and schema are created/managed by the Helm chart (`createDatabase: true`, `manageSchema: true`).

## What it creates

- **Kubernetes**: `temporal` namespace; the Temporal **Helm release** (`temporal` chart, server + frontend + matching + worker + history + web + admintools) connected to Flexible Server over TLS; a **Web ClusterIP service**; an **AGIC Ingress** routing the Application Gateway to Temporal Web at path `/temporal`.
- **Keycloak (provider)**: a `CONFIDENTIAL` OIDC client (`temporal`) with realm-roles / groups / username / email protocol mappers, redirect + logout URIs for the Temporal Web SSO flow.
- **Key Vault handover**: namespace, frontend/web endpoints, host/port, external URL, plus the Keycloak client id/secret for downstream services.

## AWS ↔ Azure mapping

| AWS | Azure |
| --- | --- |
| EKS (Helm/kubectl over EKS API) | AKS data plane via `kube_admin_config` (kubelogin optional) |
| Aurora PostgreSQL (RDS CA bundle, `verify-full`) | PostgreSQL Flexible Server (TLS `require` — encryption, no host verification) |
| ALB target group + listener rule + ASG attachment | **AGIC Ingress** (`azure/application-gateway`) |
| ACM cert on ALB listener | `appgw-ssl-certificate` annotation (`appgw_ssl_cert_name`) |
| `web.service.type: NodePort` | `web.service.type: ClusterIP` (AGIC routes to pod IPs) |
| SSM Parameter Store handover (`/${env}/riai/temporal/*`) | Key Vault secrets (`${env}-${client_id}-temporal-*`) |
| Keycloak coordinates from SSM | Keycloak coordinates from Key Vault (published by `azure/keycloak`) |
| `aws_region` | `location` (accepted for parity; unused) |

## Design decisions

1. **AKS data-plane auth** — the providers use the admin (client-cert) kubeconfig (`aks_use_admin_config = true`), which works while the foundation cluster keeps local accounts enabled. Set `aks_use_admin_config = false` to switch to `kubelogin` (Entra) once local accounts are disabled.
2. **PostgreSQL TLS** — Flexible Server enforces `require_secure_transport`, so both Temporal SQL datastores set `tls.enabled = true` with `enableHostVerification = false` (`require` mode). The AWS RDS CA-bundle download + `verify-full` path is dropped (the Temporal schema job does not mount CA certs).
3. **Advanced-visibility extension** — Temporal's SQL advanced-visibility schema runs `CREATE EXTENSION btree_gin`. Azure Flexible Server blocks any `CREATE EXTENSION` that is not allow-listed in the `azure.extensions` server parameter, so **azure/aurora** allow-lists `btree_gin` (+ `pg_trgm`). Aurora must be applied before Temporal or the schema init container crashloops.
3. **Ingress** — a single AGIC Ingress replaces the AWS ALB wiring. Temporal Web serves under `/temporal` (`TEMPORAL_UI_PUBLIC_PATH`), so the ingress does **not** strip the path prefix. With no `appgw_ssl_cert_name`, routing is HTTP-only; set it to the name of an SSL certificate **registered on the Application Gateway** to terminate TLS. Toggle with `enable_ingress`.
4. **Keycloak client** — the Temporal pipeline manages its own OIDC client in Keycloak (independent of the Keycloak pipeline), reading the admin URL/user/realm from the handover Key Vault and the admin password from workflow secrets.
5. **Domain** — unlike AWS, `azure/foundation` does not publish a domain, so `domain_name` is supplied as a variable (workflow `vars.DOMAIN_NAME`). URLs follow `https://{environment_name}.{domain_name}/temporal`.

## Handover

Reads (from `azure/foundation` + `azure/aurora` + `azure/keycloak`):

- `${env}-${client_id}-aks-cluster-name`, `...-aks-resource-group`
- `${env}-${client_id}-postgres-host`, `...-postgres-database-name`, `...-postgres-administrator-login`
- `${env}-${client_id}-keycloak-external-url`, `...-keycloak-realm-name`, `...-keycloak-realm-url`, `...-keycloak-administrator-user`

Publishes (consumed by application deployments):

- `${env}-${client_id}-temporal-namespace` / `-host` / `-port`
- `${env}-${client_id}-temporal-frontend-endpoint` / `-web-endpoint`
- `${env}-${client_id}-temporal-external-url` (when a domain is resolved)
- `${env}-${client_id}-temporal-keycloak-client-id` / `-keycloak-client-secret`

## Quick Start

### Prerequisites

- `azure/foundation`, `azure/aurora` and `azure/keycloak` applied for the target environment (handover secrets present).
- OpenTofu ≥ 1.0, and `kubelogin` only if `aks_use_admin_config = false`.

### Run

```bash
cd azure/temporal
cp terraform.tfvars.example terraform.tfvars   # edit values
tofu init \
  -backend-config="resource_group_name=<state-rg>" \
  -backend-config="storage_account_name=<state-sa>" \
  -backend-config="container_name=<state-container>" \
  -backend-config="key=temporal_<environment>.tfstate"
tofu plan  -var-file=tfvars/base.tfvars -var-file=tfvars/sandbox.tfvars
tofu apply -var-file=tfvars/base.tfvars -var-file=tfvars/sandbox.tfvars
```

Secrets (`postgresql_password`, `keycloak_admin_password`) are best provided via `TF_VAR_*` environment variables rather than `terraform.tfvars`.

### After apply

```bash
kubectl -n temporal get pods,svc,ingress
# Temporal Web: https://<environment>.<domain_name>/temporal
```

## Inputs (highlights)

`environment_name`, `client_id`, `key_vault_name`, `key_vault_resource_group_name`, `domain_name`, `aks_use_admin_config`, `enable_ingress`, `appgw_ssl_cert_name`, `keycloak_client_id`, `keycloak_admin_password` (sensitive), `postgresql_password` (sensitive). See `variables.tf`.

## Outputs (highlights)

`namespace`, `temporal_frontend_service`, `temporal_web_endpoint`, `temporal_external_url`, `keycloak_client_id`, `ingress_enabled`, `handover_secret_prefix`. See `outputs.tf`.
