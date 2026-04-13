# SecGov Infrastructure Module

This module provisions the Security & Governance (SecGov) infrastructure for the Evidence API. It follows the pattern of a single parent `main.tf` invoking sub-modules with feature flags (same as `aws/products/`).

## Current Sub-Modules

- **`modules/s3/`** — S3 bucket + IRSA role for Evidence API file storage
- **`modules/kafka-topic/`** — Strimzi `KafkaTopic` CRDs for SecGov audit topics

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
├── ssm-inputs.tf        # Read upstream SSM params (EKS, OIDC)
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
    └── kafka-topic/     # Sub-module: KafkaTopic resources for SecGov
```

## Feature Flags

| Flag | Default | Description |
|------|---------|-------------|
| `enable_s3` | `true` | S3 bucket + IRSA role for Evidence API file storage |
| `enable_kafka_topics` | `true` | Provision SecGov Kafka topics |

## SSM Parameters Written

| Parameter | Description |
|-----------|-------------|
| `/{env}/riai/secgov/s3_bucket_name` | S3 bucket name |
| `/{env}/riai/secgov/s3_bucket_arn` | S3 bucket ARN |
| `/{env}/riai/secgov/iam_role_arn` | IRSA role ARN for pod access |
| `/{env}/riai/secgov/service_account_name` | Kubernetes ServiceAccount name (written when `enable_s3` is `true`) |
| `/{env}/riai/secgov/namespace` | Kubernetes namespace (written when `enable_s3` is `true`) |
| `/{env}/riai/secgov/kafka_topic_name` | Primary SecGov Kafka topic (`secgov.audit.events`) |
| `/{env}/riai/secgov/decision_kafka_topic_name` | Decision audit Kafka topic (`secgov.decision.audit.events`) |
| `/{env}/riai/secgov/kafka/sasl_username` | Kafka SASL username for SecGov producers/consumers |
| `/{env}/riai/secgov/kafka/sasl_password` | Kafka SASL password (SecureString, SCRAM-SHA-512) |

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
| `/{env}/riai/kafka/bootstrap_servers` | Kafka pipeline |
| `/{env}/riai/kafka/security_protocol` | Kafka pipeline |
| `/{env}/riai/kafka/ssl_ca_location` | Kafka pipeline (optional) |

## Pipeline

Deployed via `ot_secgov_aws_deployment.yml`:
```
tofu plan  -var-file=tfvars/base.tfvars -var-file=tfvars/<env>.tfvars -var="environment_name=<env>" -var="client_id=<client>" -var="aws_region=<region>"
tofu apply -var-file=tfvars/base.tfvars -var-file=tfvars/<env>.tfvars -var="environment_name=<env>" -var="client_id=<client>" -var="aws_region=<region>"
```

## Pattern Reference

- S3 + IRSA: `aws/opa/opa-s3.tf`
- Module structure: `aws/products/` (single `main.tf` invoking sub-modules)