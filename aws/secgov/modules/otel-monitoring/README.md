# otel-monitoring — OpenTelemetry Monitoring Sub-Module

## Purpose

This sub-module provisions the full observability stack for the three **audit consumer applications** (`domain-event-router`, `audit-events-consumer`, `decision-audit-consumer`) running on EKS. It is invoked by the `secgov` root module when `enable_otel_monitoring = true`.

It covers three concerns:

1. **Signal collection** — AWS Distro for OpenTelemetry (ADOT) Collector running as a Kubernetes Deployment, receiving traces/metrics/logs via OTLP from instrumented pods and scraping Kafka consumer-lag metrics from the Strimzi built-in `kafkaExporter`.
2. **Signal routing** — ADOT routes metrics to CloudWatch EMF, traces to AWS X-Ray, and logs to CloudWatch Logs.
3. **Alerting** — CloudWatch Alarms on the four critical failure modes (lag, pod restarts, Kafka connectivity, PostgreSQL errors) notify via SNS email.

---

## Architecture Overview

```
┌───────────────────────────────────────────────────────────────────┐
│  EKS Cluster                                                      │
│                                                                   │
│  ┌──────────────────┐  OTLP gRPC :4317   ┌──────────────────┐   │
│  │ domain-event-    │ ──────────────────► │                  │   │
│  │ router           │                    │  ADOT Collector  │   │
│  ├──────────────────┤  OTLP gRPC :4317   │  (adot ns)       │   │
│  │ audit-events-    │ ──────────────────► │                  │   │
│  │ consumer         │                    │  Helm chart:     │   │
│  ├──────────────────┤  OTLP gRPC :4317   │  opentelemetry-  │   │
│  │ decision-audit-  │ ──────────────────► │  collector       │   │
│  │ consumer         │                    │  v0.108.0        │   │
│  └──────────────────┘                    │                  │   │
│                                          │  Image: ADOT     │   │
│  ┌──────────────────┐  Prometheus scrape │  v0.43.1         │   │
│  │ kafka-exporter   │ ──────────────────► │                  │   │
│  │ (kafka ns :9404) │                    └────────┬─────────┘   │
│  └──────────────────┘                             │              │
│                                                   │              │
└───────────────────────────────────────────────────┼──────────────┘
                                                    │
                        ┌───────────────────────────┼──────────────┐
                        │  AWS                       │              │
                        │             ┌──────────────▼───────────┐ │
                        │             │  Pipelines               │ │
                        │             │  metrics/consumer_lag    │ │
                        │             │  metrics/app             │ │
                        │             │  traces                  │ │
                        │             │  logs                    │ │
                        │             └──┬──────────┬────────────┘ │
                        │                │          │              │
                        │   ┌────────────▼──┐  ┌───▼──────────┐  │
                        │   │  CloudWatch   │  │   AWS X-Ray  │  │
                        │   │  EMF Metrics  │  │   (Traces)   │  │
                        │   │  + Logs       │  └──────────────┘  │
                        │   └──────┬────────┘                    │
                        │          │                              │
                        │   ┌──────▼────────┐  ┌─────────────┐  │
                        │   │  CloudWatch   │  │  SNS Topic  │  │
                        │   │  Alarms (×12) ├──►  → Email    │  │
                        │   └───────────────┘  └─────────────┘  │
                        └────────────────────────────────────────┘
```

---

## Resources Provisioned

| Resource | Description |
|---|---|
| `kubernetes_namespace` | `adot` namespace |
| `kubernetes_service_account` | ADOT Collector SA annotated for IRSA |
| `kubernetes_config_map` | ADOT Collector config (`relay` key) rendered from template |
| `kubernetes_cluster_role` + `kubernetes_cluster_role_binding` | K8s RBAC for pod/node/service discovery |
| `helm_release` | `opentelemetry-collector` chart deploying the ADOT image |
| `aws_iam_role` + `aws_iam_role_policy` | IRSA role with CloudWatch, X-Ray, and SSM permissions |
| `aws_kms_key` + `aws_kms_alias` | Customer-managed KMS key (`alias/riai-<env>-sns-alerts`) used to encrypt both the SNS topic and the CloudWatch log group |
| `aws_cloudwatch_log_group` | Single shared log group (`<prefix>/application-logs`) encrypted with the CMK; retention enforced at ≥ 365 days |
| `aws_cloudwatch_metric_alarm` | 12 alarms across 4 categories (see below) |
| `aws_cloudwatch_dashboard` | `riai-<env>-audit-consumers` dashboard |
| `aws_sns_topic` + `aws_sns_topic_subscription` | Alert topic encrypted with the CMK; optional email subscription |
| `aws_sns_topic_policy` | Allows CloudWatch Alarms to publish to the topic |
| `aws_ssm_parameter` | OTLP endpoint stored for consumer pods to read at deploy time |

---

## ADOT Collector Configuration (`config/adot-collector-config.yaml`)

The collector config is a [templatefile](https://developer.hashicorp.com/terraform/language/functions/templatefile) rendered at apply time. Template variables are:

| Variable | Description |
|---|---|
| `aws_region` | AWS region for exporters |
| `environment_name` | Environment label added to all telemetry |
| `cloudwatch_namespace` | CloudWatch custom metric namespace |
| `log_group_prefix` | CloudWatch Logs group prefix for consumer logs |
| `kafka_namespace` | Kubernetes namespace where Strimzi Kafka is deployed |
| `kafka_cluster_name` | Strimzi cluster name (used to resolve the kafkaExporter service) |
| `kafka_exporter_port` | Port the Strimzi kafkaExporter listens on (default: `9404`) |
| `kafka_bootstrap_servers` | Kafka bootstrap servers for the Kafka receiver |
| `kafka_security_protocol` | Kafka security protocol (`PLAINTEXT` or `SASL_SSL`) |
| `kafka_sasl_mechanism` | SASL mechanism (e.g., `PLAIN`, `SCRAM-SHA-512`) |
| `kafka_sasl_username` | SASL username for the Kafka receiver |
| `kafka_sasl_password` | SASL password for the Kafka receiver |
| `kafka_otel_topic_logs` | Kafka topic for OTel log records |
| `kafka_otel_topic_traces` | Kafka topic for OTel trace spans |
| `kafka_otel_topic_metrics` | Kafka topic for OTel metrics |

**Receivers:**
- `otlp` — gRPC `:4317`, HTTP `:4318` — receives traces, metrics, and logs from instrumented consumer pods
- `prometheus` — scrapes `{kafka_cluster_name}-kafka-exporter.{kafka_namespace}.svc.cluster.local:{kafka_exporter_port}` every 30 s, keeping only `kafka_consumergroup_lag*` metrics
- `kafka/logs`, `kafka/traces`, `kafka/metrics` — reads OTel signals published by the control-plane-api and otel-consumer to the respective Kafka topics

**Pipelines:**

| Pipeline | Receivers | Exporters |
|---|---|---|
| `metrics/consumer_lag` | prometheus | CloudWatch EMF |
| `metrics/app` | otlp | CloudWatch EMF |
| `traces` | otlp, kafka/traces | AWS X-Ray |
| `logs` | otlp, kafka/logs | CloudWatch Logs |

---

## CloudWatch Alarms

Twelve alarms are created covering the three consumer groups (`domain-event-router-group`, `audit-events-consumer-group`, `decision-audit-consumer-group`):

| # | Alarm | Metric | Trigger condition |
|---|---|---|---|
| 1–3 | `consumer-lag-<group>` | `kafka_consumergroup_lag_sum` | Lag > threshold for N consecutive minutes |
| 4–6 | `pod-restarts-<app>` | `kube_pod_container_status_restarts_total` | > N restarts in 10 min |
| 7–9 | `kafka-no-consumption-<group>` | `messages_consumed_per_minute` | 0 messages consumed over N × 5 min periods |
| 10–11 | `pg-conn-errors-<app>` | `pg_connection_errors_total` | > 0 errors (`audit-events-consumer` and `decision-audit-consumer` only) |

All alarms publish to the `riai-<env>-audit-consumer-alerts` SNS topic. If `alert_email` is set, an email subscription is created automatically.

> **Note:** `treat_missing_data = "breaching"` is set on lag and connectivity alarms — if ADOT stops scraping, these alarms enter ALARM state rather than silently passing.

---

## CloudWatch Dashboard

Dashboard name: `riai-<env>-audit-consumers`

Contains widgets arranged in 4 rows:

| Row | Widget | Description |
|---|---|---|
| 1 | Consumer Lag × 3 | One time-series widget per consumer group with alert threshold annotation |
| 2 (left) | Messages Processed / Min | All three consumers on one chart |
| 2 (right) | Application Logs | Logs Insights table — last 50 lines from `<prefix>/application-logs` |
| 3 (left) | Pod Restart Count | 10-min window bar chart with CrashLoop threshold annotation |
| 3 (right) | PostgreSQL Connection Errors | `pg_connection_errors_total` for the two DB consumers |
| 4 | Active Alarms | All 12 alarm status indicators |

Navigate to: **AWS Console → CloudWatch → Dashboards → `riai-<env>-audit-consumers`**

---

## Encryption

All sensitive resources in this module are encrypted with a **customer-managed KMS key** (`alias/riai-<env>-sns-alerts`):

- **SNS topic** — `kms_master_key_id = aws_kms_key.sns_alerts.arn`
- **CloudWatch log group** — `kms_key_id = aws_kms_key.sns_alerts.arn`

The key policy grants:
- Full admin rights to the AWS account root
- `kms:GenerateDataKey*` + `kms:Decrypt` to `cloudwatch.amazonaws.com` (alarm publishing)
- `kms:Encrypt/Decrypt/ReEncrypt*/GenerateDataKey*/DescribeKey` to `logs.amazonaws.com` (log group encryption)
- `kms:GenerateDataKey*` + `kms:Decrypt` to `sns.amazonaws.com` (message delivery)

> The GitHub Actions deployer role requires `kms:PutKeyPolicy` (in addition to `kms:CreateKey`) to manage this key. Ensure the `iam-bootstrap` KMS policy includes it.

---

## Consumer Application Expectations

For this module to emit meaningful data, each consumer pod must:

1. **Set the following environment variables** (apply the kustomize overlay):

```yaml
- name: OTEL_ENABLED
  value: "true"
- name: OTEL_SERVICE_NAME
  value: "domain-event-router"  # or audit-events-consumer, decision-audit-consumer
- name: OTEL_TRACES_EXPORTER
  value: "otlp"
- name: OTEL_METRICS_EXPORTER
  value: "otlp"
- name: OTEL_LOGS_EXPORTER
  value: "otlp"
- name: OTEL_EXPORTER_OTLP_ENDPOINT
  value: "http://adot-collector-opentelemetry-collector.adot.svc.cluster.local:4317"
- name: OTEL_EXPORTER_OTLP_PROTOCOL
  value: "grpc"
- name: OTEL_ENVIRONMENT
  value: "<environment>"  # dev | sandbox | staging | prod
- name: OTEL_XRAY_LOG_CORRELATION
  value: "true"
```

2. **Opt out of auto-injection** to avoid a duplicate SDK pipeline:

```yaml
metadata:
  annotations:
    instrumentation.opentelemetry.io/inject-python: "false"
```

3. **Emit custom metrics via OTLP** — the following metric names are expected by the CloudWatch EMF declarations and alarms:
   - `messages_consumed_total`
   - `messages_consumed_per_minute`
   - `processing_errors_total`
   - `pg_connection_errors_total` (`audit-events-consumer` and `decision-audit-consumer` only)
   - `pg_pool_exhaustion_total`

4. **Use a structured log format** with a `level` field set to `ERROR` or `WARNING` so CloudWatch Logs Insights queries can filter by severity.

---

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `aws_region` | string | — | AWS region |
| `environment_name` | string | — | Environment identifier (e.g., `devops03`) |
| `client_id` | string | — | Client identifier for tagging |
| `eks_cluster_name` | string | — | EKS cluster name |
| `eks_oidc_provider_arn` | string | — | EKS OIDC provider ARN for IRSA |
| `eks_oidc_provider_url` | string | — | EKS OIDC provider URL for IRSA |
| `adot_namespace` | string | `adot` | Kubernetes namespace for ADOT |
| `adot_service_account_name` | string | `adot-collector` | ADOT Kubernetes ServiceAccount name |
| `adot_release_name` | string | `adot-collector` | Helm release name |
| `adot_chart_version` | string | `0.108.0` | `opentelemetry-collector` chart version |
| `adot_image_tag` | string | `v0.43.1` | ADOT Collector image tag |
| `adot_deployment_mode` | string | `deployment` | `deployment` or `daemonset` |
| `adot_resources` | object | see variables.tf | CPU/memory requests and limits |
| `kafka_namespace` | string | `kafka` | Namespace where Strimzi is deployed |
| `kafka_cluster_name` | string | `kafka-cluster` | Strimzi Kafka cluster name |
| `kafka_exporter_port` | number | `9404` | Strimzi kafkaExporter metrics port |
| `kafka_bootstrap_servers` | string | — | Kafka bootstrap servers for Kafka receivers |
| `kafka_security_protocol` | string | `PLAINTEXT` | Kafka security protocol |
| `kafka_sasl_mechanism` | string | `PLAIN` | SASL mechanism |
| `kafka_sasl_username` | string | — | SASL username for Kafka receivers |
| `kafka_sasl_password` | string | — | SASL password for Kafka receivers |
| `kafka_otel_topic_logs` | string | — | Kafka topic for OTel log records |
| `kafka_otel_topic_traces` | string | — | Kafka topic for OTel trace spans |
| `kafka_otel_topic_metrics` | string | — | Kafka topic for OTel metrics |
| `consumer_namespace` | string | `security-api` | Namespace where consumer pods run |
| `consumer_log_group_prefix` | string | `/riai/audit-consumers` | CloudWatch Logs prefix |
| `log_retention_days` | number | `30` | CloudWatch log retention in days (enforced at ≥ 365 days) |
| `cloudwatch_metric_namespace` | string | — | CloudWatch custom metric namespace |
| `consumer_lag_threshold` | number | — | Messages lag threshold for alarm |
| `lag_alarm_evaluation_periods` | number | — | Consecutive periods before lag alarm fires |
| `pod_restart_threshold` | number | — | Restart count threshold for pod alarm |
| `no_consumption_evaluation_periods` | number | — | Periods of zero consumption before alarm fires |
| `pg_error_threshold` | number | — | PostgreSQL error count threshold |
| `alert_email` | string | `""` | Email address for SNS alarm notifications. Leave empty in source control — set out-of-band or via deployment inputs |
| `tags` | map(string) | `{}` | Additional resource tags |

---

## Outputs

| Name | Description |
|---|---|
| `adot_namespace` | Kubernetes namespace of the ADOT Collector |
| `adot_release_name` | Helm release name |
| `adot_release_status` | Helm release status |
| `adot_irsa_role_arn` | IRSA IAM role ARN |
| `adot_otlp_endpoint` | In-cluster OTLP gRPC endpoint — use as `OTEL_EXPORTER_OTLP_ENDPOINT` |
| `sns_topic_arn` | ARN of the SNS alert topic |
| `cloudwatch_metric_namespace` | CloudWatch custom metric namespace |
| `cloudwatch_dashboard_name` | CloudWatch dashboard name |
| `application_log_group` | CloudWatch Logs group name for all application logs |
| `alarm_arns` | Map of all CloudWatch Alarm ARNs keyed by `lag_*`, `restarts_*`, `connectivity_*`, `pg_errors_*` |

---

## Deployment

This module is not deployed independently. It is enabled through the `secgov` root module:

```hcl
# aws/secgov/tfvars/<env>.tfvars
enable_otel_monitoring = true
```

Then run the `secgov` pipeline:

```
.github/workflows/ot_secgov_aws_deployment.yml → stage: apply
```

> **Prerequisites:** The `iam-bootstrap` pipeline must be applied first with `enable_kms_access = true` so the GitHub Actions deployer role has the `kms:PutKeyPolicy` permission required to create the CMK.

To verify after deployment:

```bash
# ADOT pod is running
kubectl get pods -n adot

# Scrape job registered (should show kafka-consumer-lag)
kubectl logs -n adot -l app.kubernetes.io/name=opentelemetry-collector --tail=20 | grep "Scrape job"

# Consumer lag metrics visible in CloudWatch
# AWS Console → CloudWatch → Metrics → All metrics → Custom namespaces → <namespace> → consumergroup, topic
```

---

## Known Constraints

- **Consumer lag metrics require active consumer groups.** The `kafka_consumergroup_lag` metrics only appear in CloudWatch after consumer pods have started and committed at least one offset. The metric series will be registered but graphs will show no data until consumers are deployed.
- **`messages_consumed_per_minute` and PostgreSQL metrics require consumer app instrumentation.** These are OTLP push metrics — they only arrive if consumer pods are running and emitting them via the OTel SDK.
- **Strimzi kafkaExporter port is 9404**, not the standard 9308 used by the standalone `prometheus-community/kafka-exporter` Helm chart. The Strimzi kafkaExporter is the authoritative source when Kafka is managed by Strimzi.
- **Log retention is enforced at a minimum of 365 days** (`max(var.log_retention_days, 365)`) to satisfy Checkov CKV_AWS_66. Setting `log_retention_days` to a lower value in tfvars has no effect.
- **`alert_email` should not be committed to source control.** Leave it empty in tfvars files and configure the SNS subscription out-of-band or via a deployment-time variable override.


---

## Architecture Overview

```
┌───────────────────────────────────────────────────────────────────┐
│  EKS Cluster                                                      │
│                                                                   │
│  ┌──────────────────┐  OTLP gRPC :4317   ┌──────────────────┐   │
│  │ domain-event-    │ ──────────────────► │                  │   │
│  │ router           │                    │  ADOT Collector  │   │
│  ├──────────────────┤  OTLP gRPC :4317   │  (adot ns)       │   │
│  │ audit-events-    │ ──────────────────► │                  │   │
│  │ consumer         │                    │  Helm chart:     │   │
│  ├──────────────────┤  OTLP gRPC :4317   │  opentelemetry-  │   │
│  │ decision-audit-  │ ──────────────────► │  collector       │   │
│  │ consumer         │                    │  v0.108.0        │   │
│  └──────────────────┘                    │                  │   │
│                                          │  Image: ADOT     │   │
│  ┌──────────────────┐  Prometheus scrape │  v0.43.1         │   │
│  │ kafka-exporter   │ ──────────────────► │                  │   │
│  │ (kafka ns :9404) │                    └────────┬─────────┘   │
│  └──────────────────┘                             │              │
│                                                   │              │
└───────────────────────────────────────────────────┼──────────────┘
                                                    │
                        ┌───────────────────────────┼──────────────┐
                        │  AWS                       │              │
                        │             ┌──────────────▼───────────┐ │
                        │             │  Pipelines               │ │
                        │             │  metrics/consumer_lag    │ │
                        │             │  metrics/app             │ │
                        │             │  traces                  │ │
                        │             │  logs                    │ │
                        │             └──┬──────────┬────────────┘ │
                        │                │          │              │
                        │   ┌────────────▼──┐  ┌───▼──────────┐  │
                        │   │  CloudWatch   │  │   AWS X-Ray  │  │
                        │   │  EMF Metrics  │  │   (Traces)   │  │
                        │   │  + Logs       │  └──────────────┘  │
                        │   └──────┬────────┘                    │
                        │          │                              │
                        │   ┌──────▼────────┐  ┌─────────────┐  │
                        │   │  CloudWatch   │  │  SNS Topic  │  │
                        │   │  Alarms (×9)  ├──►  → Email    │  │
                        │   └───────────────┘  └─────────────┘  │
                        └────────────────────────────────────────┘
```

---

## Resources Provisioned

| Resource | Description |
|---|---|
| `kubernetes_namespace` | `adot` namespace |
| `kubernetes_service_account` | ADOT Collector SA annotated for IRSA |
| `kubernetes_config_map` | ADOT Collector config (`relay` key) rendered from template |
| `kubernetes_cluster_role` + `kubernetes_cluster_role_binding` | K8s RBAC for pod/node/service discovery |
| `helm_release` | `opentelemetry-collector` chart deploying the ADOT image |
| `aws_iam_role` + `aws_iam_role_policy` | IRSA role with CloudWatch, X-Ray, and SSM permissions |
| `aws_cloudwatch_log_group` | One log group per consumer app (`/riai/audit-consumers/<name>`) |
| `aws_cloudwatch_log_metric_filter` | ERROR and WARNING count filters per log group |
| `aws_cloudwatch_metric_alarm` | 9 alarms across 4 categories (see below) |
| `aws_cloudwatch_dashboard` | `riai-<env>-audit-consumers` dashboard |
| `aws_sns_topic` + `aws_sns_topic_subscription` | Alert topic with optional email subscription |
| `aws_ssm_parameter` | OTLP endpoint stored for consumer pods to read at deploy time |

---

## ADOT Collector Configuration (`config/adot-collector-config.yaml`)

The collector config is a [templatefile](https://developer.hashicorp.com/terraform/language/functions/templatefile) rendered at apply time. Template variables are:

| Variable | Description |
|---|---|
| `aws_region` | AWS region for exporters |
| `environment_name` | Environment label added to all telemetry |
| `cloudwatch_namespace` | CloudWatch custom metric namespace |
| `log_group_prefix` | CloudWatch Logs group prefix for consumer logs |
| `kafka_namespace` | Kubernetes namespace where Strimzi Kafka is deployed |
| `kafka_cluster_name` | Strimzi cluster name (used to resolve the kafkaExporter service) |
| `kafka_exporter_port` | Port the Strimzi kafkaExporter listens on (default: `9404`) |

**Receivers:**
- `otlp` — gRPC `:4317`, HTTP `:4318` — receives traces, metrics, and logs from instrumented consumer pods
- `prometheus` — scrapes `{kafka_cluster_name}-kafka-exporter.{kafka_namespace}.svc.cluster.local:{kafka_exporter_port}` every 30 s, keeping only `kafka_consumergroup_lag*` metrics

**Pipelines:**

| Pipeline | Receivers | Exporters |
|---|---|---|
| `metrics/consumer_lag` | prometheus | CloudWatch EMF |
| `metrics/app` | otlp | CloudWatch EMF |
| `traces` | otlp | AWS X-Ray |
| `logs` | otlp | CloudWatch Logs |

---

## CloudWatch Alarms

Nine alarms are created covering the three consumer groups (`domain-event-router-group`, `audit-events-consumer-group`, `decision-audit-consumer-group`):

| # | Alarm | Metric | Trigger condition |
|---|---|---|---|
| 1 | `consumer-lag-<group>` | `kafka_consumergroup_lag_sum` | Lag > threshold for N consecutive minutes |
| 2 | `pod-restarts-<app>` | `kube_pod_container_status_restarts_total` | > N restarts in 10 min |
| 3 | `kafka-no-consumption-<group>` | `messages_consumed_per_minute` | 0 messages consumed over N × 5 min periods |
| 4 | `pg-conn-errors-<app>` | `pg_connection_errors_total` | > 0 errors (audit-events and decision-audit consumers only) |

All alarms publish to the `riai-<env>-audit-consumer-alerts` SNS topic. If `alert_email` is set, an email subscription is created automatically.

> **Note:** `treat_missing_data = "breaching"` is set on lag and connectivity alarms — if ADOT stops scraping, these alarms enter ALARM state rather than silently passing.

---

## CloudWatch Dashboard

Dashboard name: `riai-<env>-audit-consumers`

Contains 6 widgets arranged in 2 rows:

- **Row 1** — Consumer lag (one widget per group, with alert threshold annotation)
- **Row 2** — Messages processed per minute per consumer

Navigate to: **AWS Console → CloudWatch → Dashboards → `riai-<env>-audit-consumers`**

---

## Consumer Application Expectations

For this module to emit meaningful data, each consumer pod must:

1. **Set the following environment variables** (apply the kustomize overlay):

```yaml
- name: OTEL_ENABLED
  value: "true"
- name: OTEL_SERVICE_NAME
  value: "domain-event-router"  # or audit-events-consumer, decision-audit-consumer
- name: OTEL_TRACES_EXPORTER
  value: "otlp"
- name: OTEL_METRICS_EXPORTER
  value: "otlp"
- name: OTEL_LOGS_EXPORTER
  value: "otlp"
- name: OTEL_EXPORTER_OTLP_ENDPOINT
  value: "http://adot-collector-opentelemetry-collector.adot.svc.cluster.local:4317"
- name: OTEL_EXPORTER_OTLP_PROTOCOL
  value: "grpc"
- name: OTEL_ENVIRONMENT
  value: "<environment>"  # dev | sandbox | staging | prod
- name: OTEL_XRAY_LOG_CORRELATION
  value: "true"
```

2. **Opt out of auto-injection** to avoid a duplicate SDK pipeline:

```yaml
metadata:
  annotations:
    instrumentation.opentelemetry.io/inject-python: "false"
```

3. **Emit custom metrics via OTLP** — the following metric names are expected by the CloudWatch EMF declarations and alarms:
   - `messages_consumed_total`
   - `messages_consumed_per_minute`
   - `processing_errors_total`
   - `pg_connection_errors_total` (audit-events-consumer and decision-audit-consumer only)
   - `pg_pool_exhaustion_total`

4. **Use a structured log format** with `level` field as `ERROR` or `WARNING` so CloudWatch metric filters can match log lines.

---

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `aws_region` | string | — | AWS region |
| `environment_name` | string | — | Environment identifier (e.g., `devops03`) |
| `client_id` | string | — | Client identifier for tagging |
| `eks_cluster_name` | string | — | EKS cluster name |
| `eks_oidc_provider_arn` | string | — | EKS OIDC provider ARN for IRSA |
| `eks_oidc_provider_url` | string | — | EKS OIDC provider URL for IRSA |
| `adot_namespace` | string | `adot` | Kubernetes namespace for ADOT |
| `adot_service_account_name` | string | `adot-collector` | ADOT Kubernetes ServiceAccount name |
| `adot_release_name` | string | `adot-collector` | Helm release name |
| `adot_chart_version` | string | `0.108.0` | `opentelemetry-collector` chart version |
| `adot_image_tag` | string | `v0.43.1` | ADOT Collector image tag |
| `adot_deployment_mode` | string | `deployment` | `deployment` or `daemonset` |
| `adot_resources` | object | see variables.tf | CPU/memory requests and limits |
| `kafka_namespace` | string | `kafka` | Namespace where Strimzi is deployed |
| `kafka_cluster_name` | string | `kafka-cluster` | Strimzi Kafka cluster name |
| `kafka_exporter_port` | number | `9404` | Strimzi kafkaExporter metrics port |
| `consumer_namespace` | string | `security-api` | Namespace where consumer pods run |
| `consumer_log_group_prefix` | string | `/riai/audit-consumers` | CloudWatch Logs prefix |
| `log_retention_days` | number | `30` | CloudWatch log retention in days |
| `cloudwatch_metric_namespace` | string | — | CloudWatch custom metric namespace |
| `consumer_lag_threshold` | number | — | Messages lag threshold for alarm |
| `lag_alarm_evaluation_periods` | number | — | Consecutive periods before lag alarm fires |
| `pod_restart_threshold` | number | — | Restart count threshold for pod alarm |
| `no_consumption_evaluation_periods` | number | — | Periods of zero consumption before alarm fires |
| `pg_error_threshold` | number | — | PostgreSQL error count threshold |
| `alert_email` | string | `""` | Email address for SNS alarm notifications |
| `tags` | map(string) | `{}` | Additional resource tags |

---

## Outputs

| Name | Description |
|---|---|
| `adot_namespace` | Kubernetes namespace of the ADOT Collector |
| `adot_release_name` | Helm release name |
| `adot_release_status` | Helm release status |
| `adot_irsa_role_arn` | IRSA IAM role ARN |
| `adot_otlp_endpoint` | In-cluster OTLP gRPC endpoint — use as `OTEL_EXPORTER_OTLP_ENDPOINT` |
| `sns_topic_arn` | ARN of the SNS alert topic |
| `cloudwatch_metric_namespace` | CloudWatch custom metric namespace |
| `cloudwatch_dashboard_name` | CloudWatch dashboard name |

---

## Deployment

This module is not deployed independently. It is enabled through the `secgov` root module:

```hcl
# aws/secgov/tfvars/<env>.tfvars
enable_otel_monitoring = true
```

Then run the `secgov` pipeline:

```
.github/workflows/ot_secgov_aws_deployment.yml → stage: apply
```

To verify after deployment:

```bash
# ADOT pod is running
kubectl get pods -n adot

# Scrape job registered (should show kafka-consumer-lag)
kubectl logs -n adot -l app.kubernetes.io/name=opentelemetry-collector --tail=20 | grep "Scrape job"

# Consumer lag metrics visible in CloudWatch
# AWS Console → CloudWatch → Metrics → All metrics → Custom namespaces → <namespace> → consumergroup, topic
```

---

## Known Constraints

- **Consumer lag metrics require active consumer groups.** The `kafka_consumergroup_lag` metrics only appear in CloudWatch after consumer pods have started and committed at least one offset. The metric series will be registered but graphs will show no data until consumers are deployed.
- **`messages_consumed_per_minute` and PostgreSQL metrics require consumer app instrumentation.** These are OTLP push metrics — they only arrive if consumer pods are running and emitting them via the OTel SDK.
- **Strimzi kafkaExporter port is 9404**, not the standard 9308 used by the standalone `prometheus-community/kafka-exporter` Helm chart. The Strimzi kafkaExporter is the authoritative source when Kafka is managed by Strimzi.
