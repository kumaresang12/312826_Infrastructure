# Dynatrace Module

Deploys the Dynatrace Operator and DynKube custom resource to EKS for full-stack observability.

## What this deploys

- `dynatrace` namespace
- Dynatrace Operator (Helm chart)
- DynKube CR configured with `cloudNativeFullStack` mode:
  - OneAgent DaemonSet on every node (APM + infrastructure)
  - ActiveGate with routing, kubernetes-monitoring, and dynatrace-api
  - Log monitoring enabled
  - Metadata enrichment enabled

## Prerequisites

### Dynatrace tokens as GitHub secrets

Tokens are stored as GitHub repository secrets (one set per AWS account):

| Secret | Description |
|--------|-------------|
| `DYNATRACE_API_TOKEN` | API token for Dynatrace tenant |
| `DYNATRACE_DATA_INGEST_TOKEN` | Data ingest token for metrics/logs |

The module creates the K8s secret automatically — no manual `kubectl` step needed.

### Required token scopes

**API token:** `activeGateTokenManagement.create`, `entities.read`, `settings.read`, `settings.write`, `DataExport`, `InstallerDownload`

**Data ingest token:** `metrics.ingest`, `logs.ingest`

## Usage

```bash
cd aws/dynatrace

tofu init -backend-config="environments/<env>.tfbackend"

tofu plan \
  -var-file="tfvars/base.tfvars" \
  -var-file="tfvars/<env_type>.tfvars" \
  -var="environment_name=<env>" \
  -var="aws_region=<region>" \
  -var="dynatrace_api_url=https://<tenant-id>.live.dynatrace.com/api" \
  -var="dynatrace_api_token=<token>" \
  -var="dynatrace_data_ingest_token=<token>"

tofu apply \
  -var-file="tfvars/base.tfvars" \
  -var-file="tfvars/<env_type>.tfvars" \
  -var="environment_name=<env>" \
  -var="aws_region=<region>" \
  -var="dynatrace_api_url=https://<tenant-id>.live.dynatrace.com/api" \
  -var="dynatrace_api_token=<token>" \
  -var="dynatrace_data_ingest_token=<token>"
```

## Inputs

| Variable | Description | Default |
|----------|-------------|---------|
| `dynatrace_api_url` | Dynatrace tenant API URL | (required) |
| `operator_chart_version` | Helm chart version | `1.4.1` |
| `skip_cert_check` | Skip TLS cert validation | `false` |
| `activegate_capabilities` | ActiveGate capabilities | `["routing", "kubernetes-monitoring", "dynatrace-api"]` |
| `activegate_resources` | ActiveGate CPU/memory | 500m/6Gi req, 1000m/6Gi limit |
| `enable_log_monitoring` | Enable log monitoring | `true` |
| `enable_metadata_enrichment` | Enable metadata enrichment | `true` |

## Outputs

| Output | Description |
|--------|-------------|
| `namespace` | Dynatrace K8s namespace |
| `operator_release_name` | Helm release name |
| `operator_chart_version` | Deployed chart version |
| `dynakube_name` | DynKube CR name |
