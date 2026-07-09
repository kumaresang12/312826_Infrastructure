# LiteLLM Proxy Terraform Module

This Terraform module deploys [LiteLLM Proxy](https://github.com/BerriAI/litellm) on Amazon EKS using the official Helm Chart.

## Overview

LiteLLM is an API proxy that provides a unified OpenAI-compatible API for multiple LLM providers:
- Azure OpenAI
- Anthropic Claude
- AWS Bedrock
- Google Gemini
- And many more...

## Features

- **Helm Chart Deployment** from `ghcr.io/berriai/litellm-helm`
- **IRSA** (IAM Roles for Service Accounts) for secure AWS Bedrock and Secrets Manager access
- **Automated model configuration** via tfvars per environment
- **Secrets from AWS Secrets Manager** — API keys and endpoints injected at deploy time
- **Configurable replicas** and resource limits
- **Optional: Ingress** via ALB (direct or nginx-ingress mode)
- **Optional: HPA** for autoscaling
- **Optional: PodDisruptionBudget** for high availability
- **SSM Parameter Store** integration for service discovery
- **Aurora/PostgreSQL** integration for persistence (optional)
- **Redis** integration for caching (optional)

## Prerequisites

- AWS Account mit entsprechenden Berechtigungen
- EKS Cluster (deployed via `foundation` Modul)
- OpenTofu >= 1.10.0
- kubectl Zugriff auf EKS Cluster
- Helm >= 3.0

## Architektur

```
┌─────────────────────────────────────────────────────────────┐
│                      EKS Cluster                            │
│  ┌───────────────────────────────────────────────────────┐ │
│  │                litellm Namespace                       │ │
│  │                                                         │ │
│  │          ┌────────────────────────────┐                │ │
│  │          │    Helm Release            │                │ │
│  │          │  (litellm-helm chart)      │                │ │
│  │          └────────────┬───────────────┘                │ │
│  │                       │                                │ │
│  │          ┌────────────▼───────────────┐                │ │
│  │          │      Deployment            │                │ │
│  │          │  (LiteLLM Proxy Pods)      │                │ │
│  │          │  ServiceAccount (IRSA)     │                │ │
│  │          └────────────┬───────────────┘                │ │
│  │                       │                                │ │
│  │          ┌────────────▼───────────────┐                │ │
│  │          │       Service              │                │ │
│  │          │     (ClusterIP)            │                │ │
│  │          └────────────┬───────────────┘                │ │
│  │                       │                                │ │
│  │          ┌────────────▼───────────────┐                │ │
│  │          │       Ingress              │ (optional)     │ │
│  │          │        (ALB)               │                │ │
│  │          └────────────────────────────┘                │ │
│  └───────────────────────────────────────────────────────┘ │
└─────────────────────────────────────────────────────────────┘
              │                     │
              ▼                     ▼
    ┌──────────────────┐  ┌──────────────────┐
    │  SSM Parameter   │  │  AWS Secrets      │
    │     Store        │  │    Manager        │
    └──────────────────┘  └──────────────────┘
                                    │
              ┌─────────────────────┼─────────────────────┐
              ▼                     ▼                     ▼
    ┌──────────────────┐  ┌──────────────────┐  ┌──────────────────┐
    │  Azure OpenAI    │  │  Anthropic API   │  │  AWS Bedrock     │
    │  (api_key +      │  │  (api_key)       │  │  (via IRSA)      │
    │   endpoint)      │  │                  │  │                  │
    └──────────────────┘  └──────────────────┘  └──────────────────┘
```

## Usage

This module is deployed via environment-specific tfvars files. The configuration is split across:

- **`tfvars/base.tfvars`** — Shared settings across all environments (namespaces, service config, IRSA enablement)
- **`tfvars/{environment_type}.tfvars`** — Per-environment resources, scaling, and model configuration

```bash
# Deploy to sandbox
tofu init
tofu plan -var-file="tfvars/base.tfvars" -var-file="tfvars/sandbox.tfvars" -var="environment_name=devops11"
tofu apply -var-file="tfvars/base.tfvars" -var-file="tfvars/sandbox.tfvars" -var="environment_name=devops11"
```

## Model Management

Models are configured declaratively in the environment tfvars files. API keys and endpoints are stored in AWS Secrets Manager.

### Secrets Handling (ASCP - Default)

By default (`enable_secrets_csi = true`), secrets are mounted directly into pods via the AWS Secrets Store CSI Driver (ASCP):

```
AWS Secrets Manager          SecretProviderClass          LiteLLM Pod
┌─────────────────┐    ┌─────────────────────────┐    ┌──────────────────────┐
│ riai/dev/        │    │ litellm-model-secrets   │    │ CSI Volume Mount     │
│   azure-openai   │◀───│   objectName: riai/...  │───▶│   /mnt/secrets/...   │
│ { api_key: ...,  │    │   objectAlias: AZURE_*  │    │                      │
│   endpoint: ...} │    │                         │    │ K8s Secret (synced)  │
│                  │    │ secretObjects:          │───▶│   envFrom:           │
│ riai/dev/        │◀───│   litellm-model-secrets │    │   - secretRef: ...   │
│   anthropic-key  │    │                         │    │                      │
└─────────────────┘    └─────────────────────────┘    └──────────────────────┘
```

**Benefits of ASCP:**
- ✅ Secrets **never** appear in Terraform state
- ✅ Secrets **never** appear in Helm release history
- ✅ Automatic rotation without pod restarts
- ✅ Fine-grained access via IRSA

### Legacy Mode (Terraform Inject)

Set `enable_secrets_csi = false` to use the legacy approach where secrets are read at `tofu apply` time:

```
AWS Secrets Manager          Terraform                    LiteLLM Pod
┌─────────────────┐    ┌─────────────────┐    ┌──────────────────────┐
│ riai/dev/        │───▶│ litellm_model   │───▶│ ENV: AZURE_OPENAI_   │
│   azure-openai   │    │   _secrets      │    │   API_KEY=sk-...     │
│ { api_key: ...,  │    │                 │    │                      │
│   endpoint: ...} │    │                 │    │ config.yaml:         │
│ riai/dev/        │───▶│                 │    │   api_key: os.environ│
│   anthropic-key  │    │                 │    │                      │
└─────────────────┘    └─────────────────┘    └──────────────────────┘
```

⚠️ **Legacy mode caveats:**
- Secrets appear in Terraform state (encrypted)
- Requires redeploy when secrets change

### AWS Bedrock (No API Keys)

- **AWS Bedrock** models need **no API keys** → the pod authenticates via IRSA (IAM role on the service account)

### Adding a New Model (Step by Step)

#### 1. Obtain the API key and endpoint

- **Azure OpenAI**: From the Azure Portal → your OpenAI resource → Keys and Endpoint
- **Anthropic**: From the [Anthropic Console](https://console.anthropic.com/) → API Keys
- **AWS Bedrock**: No keys needed — enable model access in the AWS Bedrock console

#### 2. Store the credentials in AWS Secrets Manager

For Azure OpenAI, store as a JSON secret with `api_key` and `endpoint` fields:

```bash
aws secretsmanager create-secret \
  --name "riai/{env}/azure-openai" \
  --secret-string '{"api_key":"your-key-here","endpoint":"https://your-resource.openai.azure.com"}'
```

For Anthropic, store as a plain text secret:

```bash
aws secretsmanager create-secret \
  --name "riai/{env}/anthropic-api-key" \
  --secret-string "sk-ant-your-key-here"
```

> **Note**: Use the appropriate environment prefix (`sandbox`, `dev`, `test`, `perf`, `prod`).

#### 3. Reference the secrets in the tfvars

In the environment tfvars file (e.g., `tfvars/development.tfvars`), add entries to `litellm_model_secrets`:

```hcl
litellm_model_secrets = {
  AZURE_OPENAI_API_KEY  = { secret_name = "riai/dev/azure-openai", secret_key = "api_key" }
  AZURE_OPENAI_ENDPOINT = { secret_name = "riai/dev/azure-openai", secret_key = "endpoint" }
  ANTHROPIC_API_KEY     = { secret_name = "riai/dev/anthropic-api-key" }
}
```

- `secret_key` is required for JSON secrets (extracts a specific field)
- Omit `secret_key` for plain text secrets

#### 4. Add the model to `litellm_model_list`

```hcl
litellm_model_list = [
  {
    model_name = "gpt-4o"
    litellm_params = {
      model       = "azure/gpt-4o"
      api_key     = "os.environ/AZURE_OPENAI_API_KEY"    # references secret above
      api_base    = "os.environ/AZURE_OPENAI_ENDPOINT"   # references secret above
      api_version = "2024-10-21"
    }
  },
  {
    model_name = "claude-3-5-sonnet"
    litellm_params = {
      model   = "anthropic/claude-3-5-sonnet-20241022"
      api_key = "os.environ/ANTHROPIC_API_KEY"
    }
  },
  {
    # Bedrock models: no api_key needed, IRSA handles authentication
    model_name = "bedrock-claude-sonnet"
    litellm_params = {
      model           = "bedrock/us.anthropic.claude-3-5-sonnet-20241022-v2:0"
      aws_region_name = "us-east-1"
    }
  }
]
```

#### 5. Run the pipeline

```bash
tofu plan -var-file="tfvars/base.tfvars" -var-file="tfvars/development.tfvars" -var="environment_name=devops11"
tofu apply -var-file="tfvars/base.tfvars" -var-file="tfvars/development.tfvars" -var="environment_name=devops11"
```

Terraform reads the secrets from Secrets Manager at apply time and injects them as `set_sensitive` env vars in the Helm release. The pods restart with the updated configuration.

### Rotating a Secret

1. Update the secret value in AWS Secrets Manager
2. Re-run `tofu apply` — Terraform detects the changed secret value and triggers a Helm upgrade
3. The pods restart with the new credentials

### Current Model Configuration per Environment

| Environment | Azure OpenAI | Anthropic | Bedrock |
|---|---|---|---|
| **sandbox** | gpt-4o-mini | — | claude-haiku |
| **development** | gpt-4o-mini, gpt-4o | claude-3-5-haiku | claude-haiku, claude-sonnet |
| **test** | gpt-4o-mini, gpt-4o | claude-3-5-sonnet, claude-3-5-haiku | claude-sonnet, claude-haiku |
| **performance** | gpt-4o-mini, gpt-4o | claude-3-5-sonnet, claude-3-5-haiku | claude-sonnet, claude-haiku |
| **production** | gpt-4o-mini, gpt-4o | claude-3-5-sonnet, claude-3-5-haiku | claude-sonnet, claude-haiku |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| environment_name | Environment name (e.g., devops11, prod01) | `string` | n/a | yes |
| aws_region | AWS Region | `string` | n/a | yes |
| product | Product identifier | `string` | `"riai"` | no |
| client_id | Client ID | `string` | `"312826"` | no |
| eks_cluster_name | EKS Cluster name (empty = SSM lookup) | `string` | `""` | no |
| litellm_namespace | Kubernetes namespace | `string` | `"litellm"` | no |
| create_namespace | Create namespace | `bool` | `true` | no |
| litellm_release_name | Helm release name | `string` | `"litellm"` | no |
| litellm_chart_version | Helm chart version (empty = latest) | `string` | `""` | no |
| litellm_image_tag | Docker image tag | `string` | `"main-latest"` | no |
| litellm_replicas | Number of replicas | `number` | `1` | no |
| litellm_master_key | Master key for admin operations (auto-generated if empty) | `string` | `""` | no |
| store_credentials_in_ssm | Store credentials in SSM | `bool` | `true` | no |
| enable_irsa | Enable IRSA for Bedrock/Secrets Manager access | `bool` | `false` | no |
| enable_bedrock | Grant Bedrock invoke permissions (requires IRSA) | `bool` | `false` | no |
| litellm_model_secrets | Map of env var names to Secrets Manager references | `map(object)` | `{}` | no |
| litellm_model_list | List of model configurations | `list(object)` | `[]` | no |
| litellm_config_yaml | Complete config as YAML string (overrides model_list) | `string` | `""` | no |
| litellm_extra_env | Additional environment variables | `map(string)` | `{}` | no |
| litellm_use_database | Enable PostgreSQL for persistence | `bool` | `false` | no |
| litellm_use_redis | Enable Redis for caching | `bool` | `false` | no |
| litellm_service_port | Service port | `number` | `4000` | no |
| litellm_hpa_enabled | Enable HPA | `bool` | `false` | no |
| litellm_pdb_enabled | Enable PDB | `bool` | `false` | no |

## Outputs

| Name | Description |
|------|-------------|
| litellm_namespace | Kubernetes namespace |
| litellm_release_name | Helm release name |
| litellm_service_name | Service name |
| litellm_url | Internal service URL |
| litellm_host | Internal hostname |
| litellm_port | Service port |
| litellm_ingress_host | Ingress hostname (if enabled) |
| litellm_helm_release | Helm release information |

## SSM Parameters

The module creates the following SSM Parameters (credentials are auto-generated if not provided):

| Parameter Path | Description |
|----------------|-------------|
| `/{env}/riai/litellm/url` | LiteLLM service URL |
| `/{env}/riai/litellm/host` | LiteLLM hostname |
| `/{env}/riai/litellm/port` | LiteLLM port |
| `/{env}/riai/litellm/namespace` | Kubernetes namespace |
| `/{env}/riai/litellm/master_key` | Master key for API access (SecureString) |
| `/{env}/riai/litellm/ui_username` | Admin UI username (SecureString) |
| `/{env}/riai/litellm/ui_password` | Admin UI password (SecureString) |

## Environment Variables

The following environment variables are passed to the LiteLLM container at runtime (not baked into the image):

| Variable | Description |
|----------|-------------|
| `LITELLM_MASTER_KEY` | Master key for API authentication |
| `DATABASE_URL` | PostgreSQL connection string |
| `UI_USERNAME` | Admin UI username |
| `UI_PASSWORD` | Admin UI password |
| `REDIS_URL` | Redis connection string (if enabled) |

This keeps the Docker image environment-independent - all sensitive values are injected at runtime.

## API Usage

After deployment, LiteLLM can be used as follows:

```bash
# Health Check
curl http://litellm.litellm.svc.cluster.local:4000/health

# Chat Completion (using a configured model name)
curl -X POST http://litellm.litellm.svc.cluster.local:4000/v1/chat/completions \
  -H "Authorization: Bearer sk-your-master-key" \
  -H "Content-Type: application/json" \
  -d '{
    "model": "gpt-4o",
    "messages": [{"role": "user", "content": "Hello!"}]
  }'

# List available models
curl http://litellm.litellm.svc.cluster.local:4000/v1/models \
  -H "Authorization: Bearer sk-your-master-key"
```

## Troubleshooting

### Pods not starting
```bash
kubectl get pods -n litellm
kubectl describe pod -n litellm <pod-name>
kubectl logs -n litellm <pod-name>
```

### Check configuration
```bash
kubectl get configmap -n litellm litellm-config -o yaml
```

### Verify IRSA is working
```bash
# Check the service account has the IAM role annotation
kubectl get sa -n litellm litellm -o yaml

# Verify the pod can assume the role (exec into the pod)
kubectl exec -n litellm -it <pod-name> -- aws sts get-caller-identity
```

### Health check
```bash
kubectl exec -n litellm -it <pod-name> -- curl localhost:4000/health
```

## Related Documentation

- [LiteLLM Documentation](https://docs.litellm.ai/)
- [LiteLLM GitHub](https://github.com/BerriAI/litellm)
- [LiteLLM Configuration](https://docs.litellm.ai/docs/proxy/configs)
