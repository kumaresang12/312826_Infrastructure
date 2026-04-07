# OTEL / ADOT Module — Monitoring, Alerting & Observability for Audit Consumer Pipeline

> **JIRA:** [RIAI-2829](https://acn-reinvention-ai.atlassian.net/browse/RIAI-2829) / [RIAI-2800](https://acn-reinvention-ai.atlassian.net/browse/RIAI-2800)  
> **Epic:** Evidence API Infrastructure & Deployment  
> **Component:** GHE Actions / Infrastructure Pipeline — Observability

---

## Overview

This module deploys the **AWS Distro for OpenTelemetry (ADOT) Collector** on EKS and provisions all CloudWatch monitoring resources required to ensure audit pipeline reliability.

Failure to emit audit events directly impacts Evidence Pack generation and compliance traceability. This module covers the **alerting side**; retry/reconciliation is handled by the `kafka_published` flag in the `decision_audit_events` table.

### What This Module Creates

| Resource | Description |
|----------|-------------|
| `kubernetes_namespace.adot` | Dedicated namespace for the ADOT Collector |
| `kubernetes_service_account.adot_collector` | IRSA-annotated ServiceAccount |
| `kubernetes_config_map.adot_collector_config` | ADOT Collector configuration (from `config/adot-collector-config.yaml`) |
| `helm_release.adot_collector` | ADOT Collector Helm release (opentelemetry-collector chart, ADOT image) |
| `aws_iam_role.adot_collector` | IRSA role: CloudWatch PutMetricData, Logs, X-Ray |
| `aws_cloudwatch_metric_alarm` (×10) | Four alarm types × three consumers (see table below) |
| `aws_cloudwatch_dashboard.audit_consumers` | CloudWatch dashboard with 5 widget rows |
| `aws_sns_topic.audit_consumer_alerts` | SNS topic for alarm delivery |
| `aws_cloudwatch_log_group` (×3) | One log group per consumer (`/riai/audit-consumers/*`) |
| `aws_cloudwatch_log_metric_filter` (×9) | ERROR, WARNING, and kafka_poll_failed filters per consumer |
| SSM parameters | OTLP endpoint, namespace, SNS ARN, metric namespace |

---

## Monitored Consumer Groups

| Consumer Group | Consumer Application | Namespace |
|---------------|---------------------|-----------|
| `domain-event-router-group` | `domain-event-router` | `security-api` |
| `audit-events-consumer-group` | `audit-events-consumer` | `security-api` |
| `decision-audit-consumer-group` | `decision-audit-consumer` | `security-api` |

---

## Alarm Summary

| Alarm Type | Metric | Threshold | Window |
|-----------|--------|-----------|--------|
| Consumer Lag | `kafka_consumergroup_lag_sum` | > 1000 messages | 5 consecutive 1-min periods |
| Pod Restarts | `k8s.container.restarts` | > 3 restarts | 10-minute window |
| Kafka No Consumption | `messages_consumed_per_minute` | = 0 | 3 consecutive 5-min periods (15 min) |
| PostgreSQL Errors | `pg_connection_errors_total` | > 5 | 2 consecutive 2-min periods |

All alarms publish to the `riai-{env}-audit-consumer-alerts` SNS topic.

---

## Module Structure

```
aws/otel/
├── main.tf                        # ADOT Helm release, namespace, ServiceAccount, ConfigMap
├── iam.tf                         # IRSA role + least-privilege CloudWatch/X-Ray/Logs policy
├── alarms.tf                      # CloudWatch Alarms (consumer lag, restarts, connectivity, PG errors)
├── dashboard.tf                   # CloudWatch Dashboard (5 rows: lag, throughput, errors, restarts, alarms)
├── sns.tf                         # SNS topic + policy + optional email subscription
├── log-metric-filters.tf          # Log groups + metric filters (ERROR, WARNING, kafka_poll_failed)
├── locals.tf                      # ssm_prefix, common_tags, consumer group maps
├── variables.tf                   # All input variables with descriptions and validation
├── outputs.tf                     # OTLP endpoint, IRSA ARN, dashboard name, alarm ARNs
├── ssm-inputs.tf                  # Read EKS OIDC + Kafka cluster name from SSM
├── ssm-outputs.tf                 # Write OTLP endpoint, SNS ARN, metric namespace to SSM
├── rai_specific.tf                # S3 backend config
├── versions.tf                    # Terraform version constraint
├── config/
│   └── adot-collector-config.yaml # Collector config (Prometheus receiver, EMF exporter, X-Ray, Logs)
└── tfvars/
    ├── sandbox.tfvars
    ├── development.tfvars
    ├── production.tfvars
    └── devops03.tfvars            # Named environment (devops03)
```

---

## Prerequisites

The following upstream modules must be deployed before this module:

| Dependency | Module | SSM Params Read |
|-----------|--------|-----------------|
| EKS Cluster | `aws/foundation` | `/{env}/riai/eks/cluster_name` |
| EKS OIDC | `aws/foundation` | `/{env}/riai/eks/oidc_provider_arn`, `/{env}/riai/eks/oidc_provider_url` |
| Kafka | `aws/kafka` | `/{env}/riai/kafka/cluster_name` |

Consumer pods (Tickets 4 & 5) must be deployed before alarms produce meaningful signals.

**kafka-exporter** must be deployed alongside Strimzi to expose Prometheus consumer lag metrics on port `9308`. If not yet deployed, add it to the `aws/kafka` module or deploy it separately.

---

## Deployment

### Plan

```bash
tofu init \
  -backend-config="key=otel_devops03.tfstate"

tofu plan \
  -var-file="tfvars/sandbox.tfvars" \
  -var-file="tfvars/devops03.tfvars"
```

### Apply

```bash
tofu apply \
  -var-file="tfvars/sandbox.tfvars" \
  -var-file="tfvars/devops03.tfvars"
```

### Destroy

```bash
tofu destroy \
  -var-file="tfvars/sandbox.tfvars" \
  -var-file="tfvars/devops03.tfvars"
```

---

## ADOT Collector Configuration

The collector config (`config/adot-collector-config.yaml`) is a Go `templatefile()` template populated with environment-specific values at plan time. Key pipelines:

| Pipeline | Receiver | Exporter | Purpose |
|---------|---------|---------|---------|
| `metrics/consumer_lag` | Prometheus (kafka-exporter) | CloudWatch EMF | Consumer group lag |
| `metrics/k8s_health` | k8s_cluster | CloudWatch EMF | Pod restart counts |
| `metrics/app` | OTLP | CloudWatch EMF | Custom app metrics |
| `traces` | OTLP | AWS X-Ray | Distributed traces |
| `logs` | OTLP | CloudWatch Logs | Application logs |

---

## CloudWatch Dashboard

After deployment, open the dashboard:

```
AWS Console → CloudWatch → Dashboards → riai-{env}-audit-consumers
```

The dashboard shows:
- **Row 1:** Consumer lag per group (with alert threshold line)
- **Row 2:** Messages processed/min + Application error rate from logs
- **Row 3:** Pod restart count + PostgreSQL connection errors
- **Row 4:** Alarm status widget (all alarms)

---

## OpenTelemetry Instrumentation (Consumer Applications)

To enable trace correlation and custom metrics, instrument consumer applications using:

```python
# requirements.txt additions
opentelemetry-sdk>=1.25.0
opentelemetry-exporter-otlp>=1.25.0
opentelemetry-instrumentation-psycopg2>=0.46b0
opentelemetry-instrumentation-confluent-kafka>=0.46b0
```

Set in consumer pod environment (value from SSM `/{env}/riai/otel/otlp_endpoint`):

```yaml
env:
  - name: OTEL_EXPORTER_OTLP_ENDPOINT
    valueFrom:
      # SSM injected via build-deploy pipeline
      secretKeyRef:
        name: otel-config
        key: otlp_endpoint
  - name: OTEL_SERVICE_NAME
    value: "audit-events-consumer"  # or domain-event-router, decision-audit-consumer
```

Propagate the existing `trace_id` and `request_id` from audit event payloads into the OpenTelemetry trace context for correlation in X-Ray.

---

## Smoke Test Checklist

After `apply`, verify:

1. **ADOT pod is running:** `kubectl get pods -n adot`
2. **Collector logs are clean:** `kubectl logs -n adot -l app.kubernetes.io/name=opentelemetry-collector`
3. **Metrics appear in CloudWatch:** Console → CloudWatch → Metrics → `RIAI/AuditConsumers`
4. **Log groups exist:** Console → CloudWatch → Logs → `/riai/audit-consumers/*`
5. **Alarms are in OK/INSUFFICIENT_DATA state** (not ALARM unless lag is genuinely high)
6. **SNS topic has at least one subscription** (email or Slack)
7. **Dashboard loads** without "No data" errors for lag widgets

---

## SSM Parameters Written

| Parameter | Description |
|-----------|-------------|
| `/{env}/riai/otel/adot_namespace` | ADOT Collector namespace |
| `/{env}/riai/otel/otlp_endpoint` | OTLP gRPC endpoint (port 4317) |
| `/{env}/riai/otel/otlp_http_endpoint` | OTLP HTTP endpoint (port 4318) |
| `/{env}/riai/otel/cloudwatch_metric_namespace` | CloudWatch namespace (`RIAI/AuditConsumers`) |
| `/{env}/riai/otel/sns_topic_arn` | SNS alert topic ARN |
