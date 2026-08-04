# Enterprise Memory Module

Creates the additional infrastructure stack for the **Enterprise Memory** product: a Neptune Analytics graph database with a private graph endpoint (via CLI), Keycloak authentication clients, Aurora database initialization, and all supporting SSM parameter outputs.

---

## Resources Created

### AWS — Neptune Analytics

| Resource | Details |
|----------|---------|
| `aws_neptunegraph_graph.enterprise_memory` | Neptune Analytics graph; 32 m-NCU, 0 replicas, deletion protection enabled, no public connectivity, vector search disabled |
| `aws_security_group.neptune_analytics` | Controls inbound access to the Neptune graph endpoint within the VPC |
| `null_resource` (private graph endpoint) | Creates the Neptune private graph endpoint via `aws neptune-graph create-private-graph-endpoint` CLI call (Terraform provider does not support this resource yet). The endpoint is scoped to the environment VPC. Recreated by bumping `neptune_endpoint_recreate_date`. |

### AWS — SSM Parameters (Neptune)

| Path | Content |
|------|---------|
| `/<env>/riai/enterprise_memory/neptune/graph_id` | Neptune Analytics graph ID |
| `/<env>/riai/enterprise_memory/neptune/graph_database_name` | Graph name |
| `/<env>/riai/enterprise_memory/neptune/endpoint` | Graph HTTP endpoint URL |

### Keycloak

| Resource | Type | Details |
|----------|------|---------|
| `enterprise-memory-web-core` | OIDC Client (PUBLIC) | SPA client; standard flow enabled |
| `enterprise-memory-backend-core` | OIDC Client (CONFIDENTIAL) | Service-account client, token exchange enabled |
| `enterprise_memory_admin` | Realm Role | Full administrative access to Enterprise Memory |
| `enterprise_memory_executor` | Realm Role | Executor-level access |
| `manager`, `viewer` | Client Roles | Scoped to both `enterprise-memory-web-core` and `enterprise-memory-backend-core` |
| `enterprise_memory_admin` | Group (legacy) | Mapped to `enterprise_memory_admin` realm role |
| `enterprise_memory_executor` | Group (legacy) | Mapped to `enterprise_memory_executor` realm role |
| `enterprise_memory-em_admin` | Group (RIAI-9167) | Generic group; enabled when `enable_granular_env_access = true` |
| `enterprise_memory-em_executor` | Group (RIAI-9167) | Generic group |
| Protocol Mappers | Groups, realm roles, username, email | Attached to `enterprise-memory-web-core` |
| IDP Mappers | OIDC group mappers | External-IDP group sync; enabled when `enable_oidc_role_mappers = true` |

### AWS — SSM Parameters (Keycloak & App)

| Path | Content |
|------|---------|
| `/<env>/riai/enterprise_memory/client_id` | Keycloak client ID of `enterprise-memory-web-core` |
| `/<env>/riai/enterprise_memory/backend_client_id` | Keycloak client ID of `enterprise-memory-backend-core` |
| `/<env>/riai/enterprise_memory/backend_client_secret` | Keycloak client secret (SecureString) |
| `/<env>/riai/enterprise_memory/keycloak_realm` | Realm name |
| `/<env>/riai/enterprise_memory/keycloak_url` | Keycloak external URL |
| `/<env>/riai/enterprise_memory/external_url` | Enterprise Memory application URL |
| `/<env>/riai/enterprise_memory/db/<name>/user` | DB user |
| `/<env>/riai/enterprise_memory/db/<name>/password` | DB password (SecureString) |
| `/<env>/riai/enterprise_memory/db/<name>/database` | DB name |

### Kubernetes

| Resource | Purpose |
|----------|---------|
| `kubernetes_namespace.enterprisememory_db` | Namespace for Aurora DB init jobs |
| `kubectl_manifest` — ConfigMap | SQL init script (one per database in `enterprisememory_databases`) |
| `kubectl_manifest` — Secret | Base64-encoded PostgreSQL admin credentials |
| `kubectl_manifest` — Job | Database init job; creates DB, user, schema, and grants |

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
| `neptune_endpoint_recreate_date` | `2026-07-10` | Bump this date to force recreation of the private graph endpoint |
| `vpc_id` | _(from SSM)_ | VPC where the Neptune private endpoint is provisioned |
| `private_subnet_ids` | _(from SSM)_ | Subnets for Neptune endpoint placement |
| `eks_cluster_security_group_id` | _(from SSM)_ | EKS SG allowed to reach Neptune |
| `enterprisememory_db_namespace` | `enterprisememory-db` | Kubernetes namespace for DB init jobs |
| `enterprisememory_databases` | `{}` | Map of Aurora databases to initialise |

### Neptune Private Endpoint Recreation

The Neptune private graph endpoint is managed via `null_resource` (CLI-based) because the Terraform AWS provider does not yet support this resource type. To force recreation:

```hcl
# In the environment tfvars:
neptune_endpoint_recreate_date = "YYYY-MM-DD-vN"
```

---

## Dependencies

| Dependency | Source | How it is consumed |
|------------|--------|--------------------|
| VPC ID, private subnets | Network pipeline (SSM) | Neptune private endpoint placement |
| EKS cluster security group | Foundation pipeline (SSM) | Neptune security group inbound rule |
| Aurora endpoint, admin credentials | Aurora pipeline | Database init jobs |
| `enterprise-memory-opa-manager` Keycloak role | SecGov pipeline | Looked up via `data "keycloak_role"` |
| `authorized_<oidc_alias>` realm role | Keycloak pipeline | Only when `enable_granular_env_access = true` |
