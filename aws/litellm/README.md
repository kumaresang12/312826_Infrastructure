# LiteLLM Proxy Terraform Module

Dieses Terraform-Modul deployed [LiteLLM Proxy](https://github.com/BerriAI/litellm) auf Amazon EKS mittels des offiziellen Helm Charts.

## Übersicht

LiteLLM ist ein API-Proxy, der eine einheitliche OpenAI-kompatible API für verschiedene LLM-Provider bereitstellt:
- OpenAI
- Azure OpenAI
- Anthropic Claude
- AWS Bedrock
- Google Gemini
- Und viele weitere...

## Features

- **Helm Chart Deployment** von `ghcr.io/berriai/litellm-helm`
- **Konfigurierbare Replicas** und Resource Limits
- **Secrets-Management** für Master Key und API-Keys
- **Optional: Ingress** für externe Zugriffe
- **Optional: HPA** für automatische Skalierung
- **Optional: PodDisruptionBudget** für hohe Verfügbarkeit
- **SSM Parameter Store** Integration für Service-Discovery
- **Aurora/PostgreSQL** Integration für Persistenz (optional)
- **Redis** Integration für Caching (optional)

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
                              │
                              ▼
                    ┌──────────────────┐
                    │  SSM Parameter   │
                    │     Store        │
                    └──────────────────┘
```

## Usage

### Minimal Configuration

```hcl
module "litellm" {
  source = "../../aws/litellm"

  # Environment
  environment_name = "dev01"
  aws_region       = "eu-central-1"
  product          = "riai"
  client_id        = "312826"

  # EKS
  eks_cluster_name = "riai-dev01-eks"

  # LiteLLM
  litellm_master_key = "sk-my-secret-master-key"
  
  litellm_model_list = [
    {
      model_name = "gpt-4"
      litellm_params = {
        model    = "azure/gpt-4"
        api_key  = "os.environ/AZURE_API_KEY"
        api_base = "https://my-resource.openai.azure.com"
      }
    }
  ]

  litellm_extra_env = {
    AZURE_API_KEY = "your-azure-api-key"
  }
}
```

### Full Configuration with Ingress

```hcl
module "litellm" {
  source = "../../aws/litellm"

  # Environment
  environment_name = "prod01"
  aws_region       = "eu-central-1"
  product          = "riai"
  client_id        = "312826"

  # EKS
  eks_cluster_name = "riai-prod01-eks"

  # LiteLLM Configuration
  litellm_namespace     = "litellm"
  litellm_release_name  = "litellm-proxy"
  litellm_chart_version = ""  # latest
  litellm_image_tag     = "main-latest"
  litellm_replicas      = 3
  litellm_master_key    = var.litellm_master_key
  
  litellm_model_list = [
    {
      model_name = "gpt-4"
      litellm_params = {
        model    = "azure/gpt-4"
        api_key  = "os.environ/AZURE_API_KEY"
        api_base = "https://my-resource.openai.azure.com"
      }
    },
    {
      model_name = "claude-3-opus"
      litellm_params = {
        model   = "anthropic/claude-3-opus-20240229"
        api_key = "os.environ/ANTHROPIC_API_KEY"
      }
    }
  ]

  litellm_extra_env = {
    AZURE_API_KEY     = var.azure_api_key
    ANTHROPIC_API_KEY = var.anthropic_api_key
  }

  # Database for spend tracking
  litellm_use_database = true

  # Redis for caching
  litellm_use_redis = true

  # Ingress
  litellm_ingress_enabled     = true
  litellm_ingress_host        = "litellm.example.com"
  litellm_ingress_class       = "alb"
  litellm_ingress_path        = "/"
  litellm_ingress_tls_enabled = true
  litellm_ingress_tls_secret  = "litellm-tls"
  
  litellm_ingress_annotations = {
    "alb.ingress.kubernetes.io/scheme"      = "internal"
    "alb.ingress.kubernetes.io/target-type" = "ip"
  }

  # HPA
  litellm_hpa_enabled      = true
  litellm_hpa_min_replicas = 2
  litellm_hpa_max_replicas = 10
  litellm_hpa_target_cpu   = 80
  litellm_hpa_target_memory = 80

  # Resources
  litellm_resources = {
    requests = {
      cpu    = "500m"
      memory = "512Mi"
    }
    limits = {
      cpu    = "2000m"
      memory = "2Gi"
    }
  }
}
```

### Using a Custom LiteLLM Image

You can use a custom LiteLLM image with your own modifications instead of the official image. The custom image build is integrated directly into the LiteLLM deployment workflow.

#### Step 1: Customize the Dockerfile

Edit `aws/litellm/docker/Dockerfile` with your modifications (additional packages, config files, CA certs, etc.)

#### Step 2: Deploy with Custom Image Build

Run the workflow with `build_custom_image=true`:

**Via GitHub Actions UI:**
1. Go to Actions → "OT LiteLLM AWS Deployment"
2. Click "Run workflow"
3. Select your environment (e.g., `devops03`)
4. Set `Build and use custom LiteLLM image` to `true`
5. Optionally set a specific base LiteLLM version
6. Select stage (`plan` first, then `apply`)

**Via GitHub CLI:**
```bash
# Plan first
gh workflow run "OT LiteLLM AWS Deployment" \
  -f environment=devops03 \
  -f stage=plan \
  -f build_custom_image=true \
  -f litellm_base_version=main-latest

# Then apply
gh workflow run "OT LiteLLM AWS Deployment" \
  -f environment=devops03 \
  -f stage=apply \
  -f build_custom_image=true
```

The workflow will:
1. Build the custom image from `aws/litellm/docker/Dockerfile`
2. Push it to ECR (`reinvention-ai/litellm`)
3. Deploy LiteLLM using the custom image

#### Local Build (Optional)

For local testing before pushing:
```bash
cd aws/litellm/docker
docker build -t reinvention-ai/litellm:local .
docker run -p 4000:4000 reinvention-ai/litellm:local
```

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| environment_name | Environment name (e.g., dev01, prod01) | `string` | n/a | yes |
| aws_region | AWS Region | `string` | n/a | yes |
| product | Product identifier | `string` | `"riai"` | no |
| client_id | Client ID | `string` | `"312826"` | no |
| eks_cluster_name | EKS Cluster name | `string` | `""` | no |
| litellm_namespace | Kubernetes namespace | `string` | `"litellm"` | no |
| create_namespace | Create namespace | `bool` | `true` | no |
| litellm_release_name | Helm release name | `string` | `"litellm"` | no |
| litellm_chart_version | Helm chart version | `string` | `""` (latest) | no |
| litellm_image_tag | Docker image tag | `string` | `"main-latest"` | no |
| litellm_replicas | Number of replicas | `number` | `1` | no |
| litellm_master_key | Master key for admin operations (auto-generated if empty) | `string` | `""` | no |
| store_credentials_in_ssm | Store credentials in SSM | `bool` | `true` | no |
| litellm_model_list | List of model configurations | `list(any)` | `[]` | no |
| litellm_config_yaml | Complete config as YAML string | `string` | `""` | no |
| litellm_extra_env | Additional environment variables | `map(string)` | `{}` | no |
| litellm_use_database | Enable PostgreSQL for persistence | `bool` | `false` | no |
| litellm_use_redis | Enable Redis for caching | `bool` | `false` | no |
| litellm_use_custom_image | Use custom image from ECR | `bool` | `false` | no |
| litellm_ecr_repository_name | ECR repository name for custom image | `string` | `"reinvention-ai/litellm"` | no |
| litellm_custom_image_tag | Tag for custom image | `string` | `""` | no |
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

Nach dem Deployment kann LiteLLM wie folgt verwendet werden:

```bash
# Health Check
curl http://litellm.litellm.svc.cluster.local:4000/health

# Chat Completion
curl -X POST http://litellm.litellm.svc.cluster.local:4000/v1/chat/completions \
  -H "Authorization: Bearer sk-your-master-key" \
  -H "Content-Type: application/json" \
  -d '{
    "model": "gpt-4",
    "messages": [{"role": "user", "content": "Hello!"}]
  }'

# List Models
curl http://litellm.litellm.svc.cluster.local:4000/v1/models \
  -H "Authorization: Bearer sk-your-master-key"
```

## Troubleshooting

### Pods starten nicht
```bash
kubectl get pods -n litellm
kubectl describe pod -n litellm <pod-name>
kubectl logs -n litellm <pod-name>
```

### Konfiguration prüfen
```bash
kubectl get configmap -n litellm litellm-config -o yaml
```

### Health Check
```bash
kubectl exec -n litellm -it <pod-name> -- curl localhost:4000/health
```

## Related Documentation

- [LiteLLM Documentation](https://docs.litellm.ai/)
- [LiteLLM GitHub](https://github.com/BerriAI/litellm)
- [LiteLLM Configuration](https://docs.litellm.ai/docs/proxy/configs)
