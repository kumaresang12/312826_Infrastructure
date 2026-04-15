# SecGov Infrastructure Module

This module provisions the Security & Governance (SecGov) infrastructure for the Evidence API. It follows the pattern of a single parent `main.tf` invoking sub-modules with feature flags (same as `aws/products/`).

## Current Sub-Modules

- **`modules/s3/`** — S3 bucket + IRSA role for Evidence API file storage
- **`modules/kafka-topic/`** — Strimzi `KafkaTopic` CRDs for SecGov audit topics
- **`modules/audit-aurora/`** — Audit database infrastructure (namespace, DB init job, Flyway migrations)

## Additional Managed Resources

- **Kafka topics** (via Strimzi `KafkaTopic` CRDs):
    - `secgov.audit.events`
    - `secgov.decision.audit.events`

## Structure

```
aws/secgov/
├── main.tf              # Parent module — providers, EKS data, sub-module invocations
├── locals.tf            # Naming conventions, common tags, SSM-derived values
├── variables.tf         # Feature flags, environment config, tagging variables
├── outputs.tf           # Aggregated outputs from sub-modules
├── versions.tf          # Required providers (aws, kubernetes)
├── rai_specific.tf      # Backend config (S3 backend, configured via CLI)
├── ssm-inputs.tf        # Read upstream SSM params (EKS, OIDC, Keycloak)
├── ssm-outputs.tf       # Write SSM params for downstream consumption
├── tfvars/
│   ├── base.tfvars
│   ├── sandbox.tfvars
│   ├── development.tfvars
│   ├── test.tfvars
│   ├── staging.tfvars
│   ├── performance.tfvars
│   └── production.tfvars
└── modules/
    ├── s3/              # Sub-module: S3 bucket + IRSA for Evidence API
    ├── kafka-topic/     # Sub-module: KafkaTopic resources for SecGov
    └── audit-aurora/     # Sub-module: Audit database infrastructure
```

## Feature Flags

| Flag | Default | Description |
|------|---------|-------------|
| `enable_s3` | `true` | S3 bucket + IRSA role for Evidence API file storage |
| `enable_tenant_setup` | `false` | Create the `tenant_a` Keycloak realm, 4 OIDC clients, 6 test users, client roles, and OBO scope mappings on the existing Keycloak instance. Set `true` for sandbox and development environments. Requires the `ot_keycloak_aws_deployment` pipeline to have run first so the external URL is available in SSM. |
| `enable_kafka_topics` | `true` | Provision SecGov Kafka topics |
| `enable_audit` | `true` | Audit database infrastructure (namespace, DB init, Flyway migrations) |

## SSM Parameters Written

| Parameter | Description |
|-----------|-------------|
| `/{env}/riai/secgov/s3_bucket_name` | S3 bucket name |
| `/{env}/riai/secgov/s3_bucket_arn` | S3 bucket ARN |
| `/{env}/riai/secgov/iam_role_arn` | IRSA role ARN for pod access |
| `/{env}/riai/secgov/service_account_name` | Kubernetes ServiceAccount name (written when `enable_s3` is `true`) |
| `/{env}/riai/secgov/namespace` | Kubernetes namespace (written when `enable_s3` is `true`) |
| `/{env}/riai/secgov/keycloak_realm_name` | Active Keycloak realm name for JWT validation (written when `enable_tenant_setup` is `true`) |
| `/{env}/riai/secgov/keycloak_url` | Keycloak external URL (written when `enable_tenant_setup` is `true`) |
| `/{env}/riai/secgov/keycloak_issuer_url` | Keycloak OIDC issuer URL (written when `enable_tenant_setup` is `true`) |
| `/{env}/riai/secgov/kafka_topic_name` | Primary SecGov Kafka topic (`secgov.audit.events`) |
| `/{env}/riai/secgov/decision_kafka_topic_name` | Decision audit Kafka topic (`secgov.decision.audit.events`) |
| `/{env}/riai/secgov/kafka/sasl_username` | Kafka SASL username for SecGov producers/consumers |
| `/{env}/riai/secgov/kafka/sasl_password` | Kafka SASL password (SecureString, SCRAM-SHA-512) |
| `/{env}/riai/audit/namespace` | Audit Kubernetes namespace (SecureString) |
| `/{env}/riai/audit/database_name` | Audit database name (SecureString) |
| `/{env}/riai/audit/database_host` | Audit database host / Aurora endpoint (SecureString) |
| `/{env}/riai/audit/database_port` | Audit database port (SecureString) |
| `/{env}/riai/audit/database_user` | Audit database username (SecureString) |
| `/{env}/riai/audit/database_password` | Audit database password (SecureString) |

## Kafka Topic Policy

- `secgov.audit.events`: minimum 3 partitions (validated, default 3)
- `secgov.decision.audit.events`: minimum 3 partitions (validated, default 3)
- **Authentication**: SCRAM-SHA-512 via Strimzi `KafkaUser`
- **Consumer Groups** (with Read/Describe ACLs):
  - `domain-event-router-group`
  - `audit-events-consumer-group`
  - `decision-audit-consumer-group`
- Replication defaults by environment type:
    - `sandbox`: `1`
    - `development`: `1`
    - `test`: `2`
    - `staging`: `2`
    - `performance`: `3`
    - `production`: `3`
- Retention defaults by environment type:
    - `sandbox`: 7 days
    - `development`: 14 days
    - `test`: 14 days
    - `staging`: 14 days
    - `performance`: 14 days
    - `production`: 30 days

## SSM Parameters Read (Dependencies)

| Parameter | Source |
|-----------|--------|
| `/{env}/riai/eks/cluster_name` | Foundation pipeline |
| `/{env}/riai/eks/oidc_provider_arn` | Foundation pipeline |
| `/{env}/riai/eks/oidc_provider_url` | Foundation pipeline |
| `/{env}/riai/keycloak/external_url` | Keycloak pipeline (`enable_tenant_setup = true` only) |
| `/{env}/riai/kafka/bootstrap_servers` | Kafka pipeline |
| `/{env}/riai/kafka/security_protocol` | Kafka pipeline |
| `/{env}/riai/kafka/ssl_ca_location` | Kafka pipeline (optional) |
| `/{env}/riai/aurora/cluster_endpoint` | Aurora pipeline (when `enable_audit` + `use_aurora_ssm`) |

## Pipeline

Deployed via `ot_secgov_aws_deployment.yml`:
```
tofu plan  -var-file=tfvars/base.tfvars -var-file=tfvars/<env>.tfvars -var="environment_name=<env>" -var="client_id=<client>" -var="aws_region=<region>"
tofu apply -var-file=tfvars/base.tfvars -var-file=tfvars/<env>.tfvars -var="environment_name=<env>" -var="client_id=<client>" -var="aws_region=<region>"
```

For sandbox environments with the `tenant_a` testing realm (e.g., devops17), the Keycloak pipeline **must** be applied before secgov:
```
# 1. Run keycloak pipeline with tenant_a realm
tofu apply -var="keycloak_realm_name=tenant_a" ...

# 2. Run secgov pipeline (sandbox.tfvars has enable_tenant_setup = true)
#    This automatically creates the tenant_a realm, 4 OIDC clients, 6 test users
#    (admin, user, manager, viewer, invalid, contributor), their client roles,
#    and OBO scope mappings via the keycloak-tenant sub-module.
#    Only create users manually (see Bruno collection: 00-SetupKeycloak/Tenant_X)
#    if the keycloak-tenant provisioning is not enabled or has not been applied.
tofu apply -var-file=tfvars/base.tfvars -var-file=tfvars/sandbox.tfvars ...
```

## Pattern Reference

- S3 + IRSA: `aws/opa/opa-s3.tf`
- Module structure: `aws/products/` (single `main.tf` invoking sub-modules)
