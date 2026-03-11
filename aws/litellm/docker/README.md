# Custom LiteLLM Image

This directory contains the Dockerfile for building a customized LiteLLM image.

## Overview

The custom LiteLLM image extends the official `ghcr.io/berriai/litellm` image with project-specific customizations such as:

- Additional Python packages
- Custom configuration files
- Enterprise CA certificates
- Custom plugins or middleware

## Building the Image

### Via Deployment Workflow (Recommended)

The custom image build is integrated into the LiteLLM deployment workflow. Run the workflow with `build_custom_image=true`:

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
1. Build the image from this Dockerfile
2. Push it to ECR (`reinvention-ai/litellm`) - repository auto-created
3. Deploy LiteLLM using the custom image

### Local Build (For Testing)

```bash
# Build with default tag
docker build -t reinvention-ai/litellm:latest .

# Build with specific LiteLLM version
docker build --build-arg LITELLM_VERSION=v1.34.0 -t reinvention-ai/litellm:v1.34.0 .

# Test locally
docker run -p 4000:4000 reinvention-ai/litellm:latest
curl http://localhost:4000/health
```

## ECR Repository

The ECR repository is automatically created by the CI/CD action:
- Repository name: `reinvention-ai/litellm`
- Auto-created on first build
- Lifecycle policy: keeps last 50 tagged images

## Directory Structure

```
docker/
├── Dockerfile          # Main Dockerfile
├── README.md          # This file
├── config/            # Custom configuration files (optional)
└── certs/             # Custom CA certificates (optional)
```

## Common Customizations

### Adding Python Packages

```dockerfile
RUN pip install --no-cache-dir \
    opentelemetry-exporter-otlp==1.24.0 \
    your-custom-package==1.0.0
```

### Adding Enterprise CA Certificates

```dockerfile
COPY certs/enterprise-ca.crt /usr/local/share/ca-certificates/
RUN update-ca-certificates
```

### Custom LiteLLM Config

```dockerfile
COPY config/litellm_config.yaml /app/config.yaml
CMD ["--config", "/app/config.yaml", "--port", "4000"]
```

## Testing Locally

```bash
# Run with default settings
docker run -p 4000:4000 reinvention-ai/litellm:latest

# Run with environment variables
docker run -p 4000:4000 \
    -e LITELLM_MASTER_KEY=sk-test-key \
    -e DATABASE_URL=postgresql://... \
    reinvention-ai/litellm:latest

# Access the API
curl http://localhost:4000/health
```
