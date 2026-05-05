# SecGov Infrastructure Module

This module provisions the Security & Governance (SecGov) infrastructure for the Evidence API. It follows the pattern of a single parent `main.tf` invoking sub-modules with feature flags (same as `aws/products/`).

## Current Sub-Modules

- **`modules/s3/`** — S3 bucket + IRSA role for Evidence API file storage
- **`modules/kafka-topic/`** — Strimzi `KafkaTopic` CRDs for SecGov audit topics
- **`modules/audit-aurora/`** — Audit database infrastructure (namespace, DB init job, Flyway migrations)
- **`modules/keycloak-tenant/`** — Keycloak realm, 4 OIDC clients, 6 test users, client roles, and OBO scope mappings (enabled when `enable_tenant_setup = true`)
- **`modules/otel-monitoring/`** — ADOT Collector, CloudWatch alarms/dashboard/log group, SNS alerting for the audit consumer pipeline (enabled when `enable_otel_monitoring = true`)

## Additional Managed Resources

- **Kafka topics** (via Strimzi `KafkaTopic` CRDs):
    - `secgov.audit.events` — SecGov domain event audit trail
    - `secgov.decision.audit.events` — OPA decision audit trail
    - `otel-logs` — OTel log records exported by control-plane-api and otel-consumer
    - `otel-metrics` — OTel metric points exported by control-plane-api and otel-consumer
    - `otel-traces` — OTel trace spans exported by control-plane-api and otel-consumer

## Structure

```
aws/secgov/
├── main.tf              # Parent module — providers, EKS data, sub-module invocations
├── locals.tf            # Naming conventions, common tags, SSM-derived values, kafka topic/consumer group definitions
├── variables.tf         # Feature flags, environment config, tagging variables
├── outputs.tf           # Aggregated outputs from sub-modules
├── versions.tf          # Required providers (aws, kubernetes, kubectl)
├── rai_specific.tf      # Backend config (S3 backend, configured via CLI)
├── ssm-outputs.tf       # Write SSM params for downstream consumption
├── ssm-inputs.tf        # Read SSM params from upstream pipelines (EKS, Aurora, Keycloak)
├── tfvars/
│   ├── base.tfvars      # Shared defaults for all environments
│   ├── sandbox.tfvars
│   ├── development.tfvars
│   ├── test.tfvars
│   ├── staging.tfvars
│   ├── performance.tfvars
│   └── production.tfvars
└── modules/
    ├── s3/              # Sub-module: S3 bucket + IRSA for Evidence API
    ├── kafka-topic/     # Sub-module: KafkaTopic resources for SecGov
    ├── audit-aurora/    # Sub-module: Audit database infrastructure
    ├── keycloak-tenant/ # Sub-module: Keycloak realm + OIDC clients + test users
    └── otel-monitoring/ # Sub-module: ADOT Collector + CloudWatch alarms + dashboard
```

## Feature Flags

| Flag | Default | Description |
|------|---------|-------------|
| `enable_s3` | `true` | S3 bucket + IRSA role for Evidence API file storage |
| `enable_tenant_setup` | `false` | Create the `tenant_a` Keycloak realm, 4 OIDC clients, 6 test users, client roles, and OBO scope mappings on the existing Keycloak instance. Set `true` for sandbox and development environments. Requires the `ot_keycloak_aws_deployment` pipeline to have run first so the external URL is available in SSM. |
| `enable_kafka_topics` | `true` | Provision SecGov Kafka topics (audit, decision-audit, and OTel topics) |
| `enable_kafka_user` | `false` | Create Strimzi `KafkaUser` with SCRAM-SHA-512 SASL credentials. Set `false` for PLAINTEXT clusters. |
| `enable_audit` | `true` | Audit database infrastructure (namespace, DB init, Flyway migrations) |
| `enable_otel_monitoring` | `false` | Deploy the ADOT Collector, CloudWatch alarms (×12), dashboard, log group, CMK encryption, and SNS alert topic for the audit consumer pipeline. Set `true` for sandbox and environments where OTel signal collection is needed. |

## SSM Parameters Written

All paths use the prefix `/{env}/riai/` where `{env}` is the `environment_name` variable (e.g., `devops19`, `dev01`).

### S3 / IRSA (`enable_s3 = true`)

| Parameter | Description |
|-----------|-------------|
| `/riai/secgov/s3_bucket_name` | S3 bucket name |
| `/riai/secgov/s3_bucket_arn` | S3 bucket ARN |
| `/riai/secgov/iam_role_arn` | IRSA role ARN for pod S3 access |
| `/riai/secgov/service_account_name` | Kubernetes ServiceAccount name |
| `/riai/secgov/namespace` | Kubernetes namespace |

### Keycloak (`enable_tenant_setup = true`)

| Parameter | Description |
|-----------|-------------|
| `/riai/secgov/keycloak_realm_name` | Active Keycloak realm name for JWT validation |
| `/riai/secgov/keycloak_url` | Keycloak external URL |
| `/riai/secgov/keycloak_issuer_url` | Keycloak OIDC issuer URL |

### Kafka Topics (`enable_kafka_topics = true`)

| Parameter | Description |
|-----------|-------------|
| `/riai/secgov/kafka_topic_name` | Primary audit topic (`secgov.audit.events`) |
| `/riai/secgov/decision_kafka_topic_name` | Decision audit topic (`secgov.decision.audit.events`) |
| `/riai/secgov/kafka_audit_topic` | Audit topic name (env var alias — `KAFKA_AUDIT_TOPIC`) |

### Kafka Credentials (`enable_kafka_topics = true`)

| Parameter | Description |
|-----------|-------------|
| `/riai/secgov/kafka/sasl_username` | Kafka SASL username for SecGov producers/consumers |
| `/riai/secgov/kafka/sasl_password` | Kafka SASL password (SecureString, SCRAM-SHA-512) |
| `/riai/secgov/kafka/security_protocol` | Kafka security protocol (`PLAINTEXT` or `SASL_SSL`) |
| `/riai/secgov/kafka/sasl_mechanism` | Kafka SASL mechanism (e.g., `SCRAM-SHA-512`) |

### Audit Database (`enable_audit = true`)

| Parameter | Description |
|-----------|-------------|
| `/riai/secgov/sec_gov_ctrl_plane_audit_database_schema` | Control-plane-api audit DB schema name |
| `/riai/audit/namespace` | Audit Kubernetes namespace (SecureString) |
| `/riai/audit/database_name` | Audit database name (SecureString) |
| `/riai/audit/database_host` | Audit database host / Aurora endpoint (SecureString) |
| `/riai/audit/database_port` | Audit database port (SecureString) |
| `/riai/audit/database_user` | Audit database username (SecureString) |
| `/riai/audit/database_password` | Audit database password (SecureString) |

### OTel Monitoring (`enable_otel_monitoring = true`)

| Parameter | Description |
|-----------|-------------|
| `/riai/otel/otlp_endpoint` | ADOT Collector in-cluster OTLP gRPC endpoint |
| `/riai/otel/adot_namespace` | Kubernetes namespace where ADOT is deployed |
| `/riai/otel/sns_topic_arn` | SNS topic ARN for alarm notifications |
| `/riai/otel/cloudwatch_metric_namespace` | CloudWatch custom metric namespace |
| `/riai/otel/irsa_role_arn` | IAM Role ARN for the ADOT Collector IRSA |

### Shared Application Config (always written)

These parameters are read by both `control-plane-api` and `otel-consumer` at deploy time via their GitHub Actions workflows.

**General**

| Parameter | Env var | Description |
|-----------|---------|-------------|
| `/riai/secgov/pythonunbuffered` | `PYTHONUNBUFFERED` | Disable Python output buffering |
| `/riai/secgov/log_level` | `LOG_LEVEL` | Application log level |
| `/riai/secgov/opa_authz_policy` | `OPA_AUTHZ_POLICY` | OPA policy path for authorisation decisions |
| `/riai/secgov/opa_policy_version` | `OPA_POLICY_VERSION` | OPA policy schema version |
| `/riai/secgov/cors_origins` | `CORS_ORIGINS` | JSON array of allowed CORS origins |
| `/riai/secgov/enable_security_headers` | `ENABLE_SECURITY_HEADERS` | Toggle security response headers |

**Kafka**

| Parameter | Env var | Description |
|-----------|---------|-------------|
| `/riai/secgov/kafka_serialization` | `KAFKA_SERIALIZATION` | Message serialisation format |
| `/riai/secgov/kafka_schema_registry_url` | `KAFKA_SCHEMA_REGISTRY_URL` | Schema Registry URL |
| `/riai/secgov/kafka_topic_traces` | `KAFKA_TOPIC_TRACES` | Kafka topic for OTel trace spans |
| `/riai/secgov/kafka_topic_logs` | `KAFKA_TOPIC_LOGS` | Kafka topic for OTel log records |
| `/riai/secgov/kafka_topic_metrics` | `KAFKA_TOPIC_METRICS` | Kafka topic for OTel metric points |
| `/riai/secgov/kafka_decision_audit_service` | `KAFKA_DECISION_AUDIT_SERVICE` | Logical service name on decision audit events |
| `/riai/secgov/kafka_decision_audit_event_version` | `KAFKA_DECISION_AUDIT_EVENT_VERSION` | Schema version for decision audit events |
| `/riai/secgov/kafka_decision_audit_event_type_base` | `KAFKA_DECISION_AUDIT_EVENT_TYPE_BASE` | Base event type string for decision audit events |

**Kafka Producer**

| Parameter | Env var | Description |
|-----------|---------|-------------|
| `/riai/secgov/kafka_producer_enable_idempotence` | `KAFKA_PRODUCER_ENABLE_IDEMPOTENCE` | Enable idempotent producer |
| `/riai/secgov/kafka_producer_acks` | `KAFKA_PRODUCER_ACKS` | Producer acknowledgement mode |
| `/riai/secgov/kafka_producer_retries` | `KAFKA_PRODUCER_RETRIES` | Retries on transient failures |
| `/riai/secgov/kafka_producer_retry_backoff_ms` | `KAFKA_PRODUCER_RETRY_BACKOFF_MS` | Backoff between retries (ms) |
| `/riai/secgov/kafka_producer_linger_ms` | `KAFKA_PRODUCER_LINGER_MS` | Linger time before batch send (ms) |
| `/riai/secgov/kafka_producer_batch_size` | `KAFKA_PRODUCER_BATCH_SIZE` | Maximum bytes per batch |
| `/riai/secgov/kafka_producer_compression_type` | `KAFKA_PRODUCER_COMPRESSION_TYPE` | Compression algorithm |
| `/riai/secgov/kafka_producer_flush_timeout_seconds` | `KAFKA_PRODUCER_FLUSH_TIMEOUT_SECONDS` | Flush timeout on shutdown |

**OpenTelemetry (OTel SDK)**

| Parameter | Env var | Description |
|-----------|---------|-------------|
| `/riai/secgov/otel_enabled` | `OTEL_ENABLED` | Master switch for the OTel SDK |
| `/riai/secgov/control_plane_api/otel_service_name` | `OTEL_SERVICE_NAME` | Service name for control-plane-api |
| `/riai/secgov/otel_consumer/otel_service_name` | `OTEL_SERVICE_NAME` | Service name for otel-consumer |
| `/riai/secgov/otel_environment` | `OTEL_ENVIRONMENT` | Environment label added to all telemetry |
| `/riai/secgov/otel_traces_exporter` | `OTEL_TRACES_EXPORTER` | Traces exporter (`kafka` in all envs) |
| `/riai/secgov/otel_metrics_exporter` | `OTEL_METRICS_EXPORTER` | Metrics exporter (`kafka` in all envs) |
| `/riai/secgov/otel_logs_exporter` | `OTEL_LOGS_EXPORTER` | Logs exporter (`kafka` in all envs) |
| `/riai/secgov/otel_exporter_otlp_endpoint` | `OTEL_EXPORTER_OTLP_ENDPOINT` | OTLP gRPC endpoint (ADOT Collector) |
| `/riai/secgov/otel_exporter_otlp_protocol` | `OTEL_EXPORTER_OTLP_PROTOCOL` | OTLP protocol (`grpc`) |
| `/riai/secgov/otel_xray_log_correlation` | `OTEL_XRAY_LOG_CORRELATION` | Enable X-Ray trace ID injection into logs |

## Kafka Topic Policy

- `secgov.audit.events`: minimum 3 partitions (validated, default 3)
- `secgov.decision.audit.events`: minimum 3 partitions (validated, default 3)
- **Authentication**: SCRAM-SHA-512 via Strimzi `KafkaUser`
- **Consumer Groups** (with Read/Describe ACLs):
  - `domain-event-router-group`
  - `audit-events-consumer-group`
  - `decision-audit-consumer-group`
  - `otel-logs-consumer-group`
  - `otel-metrics-consumer-group`
  - `otel-traces-consumer-group`
  - `adot-otel-logs` (ADOT Kafka receiver)
  - `adot-otel-metrics` (ADOT Kafka receiver)
  - `adot-otel-traces` (ADOT Kafka receiver)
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
