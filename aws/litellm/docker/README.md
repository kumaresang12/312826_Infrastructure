# LiteLLM Custom Docker Image

This directory contains the Dockerfile for building a custom LiteLLM image with MCP (Model Context Protocol) server dependencies pre-installed.

## Overview

The custom image extends the official `ghcr.io/berriai/litellm` base image with:

- **Node.js & npm** - Required for Node.js-based MCP servers
- **@pollinations/model-context-protocol** - Image/text/audio generation via Pollinations API
- **tavily-mcp** - Web search capabilities via Tavily API
- **mcp-server-fetch** - HTTP fetch capabilities for LLMs
- **skillz** - Additional MCP tools

## Why Use a Custom Image?

The default LiteLLM deployment requires manual installation of these dependencies after each pod restart. Using a custom image ensures:

- ✅ **Persistence** - Dependencies survive pod restarts
- ✅ **Fast startup** - No installation delay on pod initialization
- ✅ **Reproducibility** - Consistent environment across deployments
- ✅ **Scalability** - All replicas get the same pre-configured image

## Building the Image

### Option 1: GitHub Actions (Recommended)

Run the `build_litellm_image.yml` workflow:

1. Go to Actions → Build LiteLLM Custom Image
2. Click "Run workflow"
3. Configure the build:
   - `aws_account`: Target AWS account (SANDBOX, ENGINEERING, PRODUCTION)
   - `aws_region`: AWS region (default: `eu-west-1`)
   - `litellm_version`: Base LiteLLM version (default: `v1.83.7-stable`)
   - `image_tag`: Custom tag (auto-generated if empty)

The workflow will:
- Build the image
- Push to ECR (`<account>.dkr.ecr.<region>.amazonaws.com/reinvention-ai/litellm`)
- Run security scanning (Trivy)
- Update account-level SSM parameters with the new image tag:
  - `/riai/litellm/custom_image_repository`
  - `/riai/litellm/custom_image_tag`

### Option 2: Local Build

```bash
# Navigate to the docker directory
cd aws/litellm/docker

# Build with default LiteLLM version
docker build -t reinvention-ai/litellm:latest .

# Build with specific LiteLLM version
docker build --build-arg LITELLM_VERSION=v1.50.0 -t reinvention-ai/litellm:v1.50.0 .

# Push to ECR (after authenticating)
aws ecr get-login-password --region eu-west-1 | docker login --username AWS --password-stdin <account>.dkr.ecr.eu-west-1.amazonaws.com
docker tag reinvention-ai/litellm:latest <account>.dkr.ecr.eu-west-1.amazonaws.com/reinvention-ai/litellm:latest
docker push <account>.dkr.ecr.eu-west-1.amazonaws.com/reinvention-ai/litellm:latest
```

## Using the Custom Image in Terraform

After building and pushing the image, configure Terraform to use it:

```hcl
# In your environment tfvars file (e.g., sandbox.tfvars)
litellm_image_repository = "123456789.dkr.ecr.eu-west-1.amazonaws.com/reinvention-ai/litellm"
litellm_image_tag        = "main-20240101-abc123"
```

Or leave `litellm_image_repository` empty to continue using the official image:

```hcl
# Uses official ghcr.io/berriai/litellm image
litellm_image_tag = "main-latest"
```

## Image Lifecycle

The GitHub Actions workflow manages image lifecycle:

| Trigger | Tag Format | Example |
|---------|------------|---------|
| Push to `main` | `main-YYYYMMDD-SHA` | `main-20240107-a1b2c3d4` |
| Push to `dev` | `dev-YYYYMMDD-SHA` | `dev-20240107-a1b2c3d4` |
| Release | Version tag | `v1.0.0` |
| Manual | Custom or auto | `custom-hotfix-1` |

Additionally, every image is tagged with:
- `sha-<commit>` - Immutable reference by commit SHA
- `latest` - Points to the most recent build

## ECR Lifecycle Policy

The workflow automatically configures ECR lifecycle rules:
- Keep last 10 untagged images
- Keep last 50 tagged images (with `v`, `sha-`, `main-`, `dev-` prefixes)

## Customizing the Image

To add more MCP servers or dependencies:

1. Edit the `Dockerfile`
2. Add your packages to the appropriate section:
   - Node.js packages: Add to the `npm install -g` command
   - Python packages: Add to the `pip install` command
3. Commit and push to trigger a new build

## Troubleshooting

### Image pull errors

Ensure the EKS nodes have permission to pull from ECR:
- The nodes should have the `AmazonEC2ContainerRegistryReadOnly` policy
- Or use IRSA with ECR read permissions

### MCP server not found

Verify the package was installed correctly:

```bash
kubectl exec -n litellm <pod-name> -- which pollinations-mcp
kubectl exec -n litellm <pod-name> -- python -c "import mcp_server_fetch"
```

### Build failures

Check the GitHub Actions logs for:
- Base image availability (`ghcr.io/berriai/litellm`)
- npm/pip installation errors
- ECR push permissions
