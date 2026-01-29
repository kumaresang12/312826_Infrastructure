# Dynamic URL Validation Guide

This guide explains how to validate the dynamic URL construction system implemented across all infrastructure modules.

## Overview

The dynamic URL system derives service URLs from:
1. **Environment name** (e.g., `devops03`, `prod01`)
2. **Base domain name** (e.g., `app-coe.com`)

Resulting in URLs like: `https://devops03.app-coe.com/keycloak`

## Validation Tasks

This guide covers the validation tasks:
- **T-01.11**: Test URL derivation in dev environment
- **T-01.12**: Validate all services are accessible via derived URLs

## Quick Start

### Using the Validation Workflow

1. Go to **Actions** → **Test Dynamic URL Validation**
2. Click **Run workflow**
3. Select your environment (e.g., `devops03`)
4. Choose test level:
   - `ssm-only` - Just validate SSM parameters
   - `health-check` - SSM + external health checks
   - `full` - SSM + health + internal cluster validation

### Manual Validation

#### Step 1: Verify SSM Parameters

```bash
# Set your environment
ENVIRONMENT="devops03"
AWS_REGION="eu-west-1"

# Check domain name is configured
aws ssm get-parameter \
  --name "/${ENVIRONMENT}/riai/environment/domain_name" \
  --query 'Parameter.Value' \
  --output text

# Check base URL
aws ssm get-parameter \
  --name "/${ENVIRONMENT}/riai/environment/base_url" \
  --query 'Parameter.Value' \
  --output text

# Check service URLs
for service in keycloak temporal milvus opa; do
  echo "${service}: $(aws ssm get-parameter \
    --name "/${ENVIRONMENT}/riai/${service}/external_url" \
    --query 'Parameter.Value' \
    --output text 2>/dev/null || echo 'not set')"
done
```

#### Step 2: Test URL Accessibility

```bash
# Test each service endpoint
KEYCLOAK_URL=$(aws ssm get-parameter --name "/${ENVIRONMENT}/riai/keycloak/external_url" --query 'Parameter.Value' --output text)
TEMPORAL_URL=$(aws ssm get-parameter --name "/${ENVIRONMENT}/riai/temporal/external_url" --query 'Parameter.Value' --output text)
MILVUS_URL=$(aws ssm get-parameter --name "/${ENVIRONMENT}/riai/milvus/external_url" --query 'Parameter.Value' --output text)
OPA_URL=$(aws ssm get-parameter --name "/${ENVIRONMENT}/riai/opa/external_url" --query 'Parameter.Value' --output text)

# Keycloak health check
curl -sk "${KEYCLOAK_URL}/health" | jq .

# Temporal cluster info
curl -sk "${TEMPORAL_URL}/api/v1/cluster-info" | jq .

# Milvus health
curl -sk "${MILVUS_URL}/healthz"

# OPA health
curl -sk "${OPA_URL}/health" | jq .
```

## Validation Workflow Details

### Job 1: Validate Environment

Checks that the GitHub environment exists and is properly configured.

**What it validates:**
- GitHub environment exists
- Required environment variables are set

### Job 2: Validate SSM URL Parameters (T-01.11)

Validates that SSM parameters contain correctly derived URLs.

**What it validates:**
1. `domain_name` is configured in SSM
2. Domain name matches expected value (if provided)
3. `base_url` follows pattern `https://{environment}.{domain}`
4. Service URLs follow pattern `{base_url}/{service}`
5. Keycloak realm URL follows pattern `{keycloak_url}/realms/riai-sec`

**SSM Parameters Checked:**

| Parameter Path | Expected Format |
|----------------|-----------------|
| `/{env}/riai/environment/domain_name` | `app-coe.com` |
| `/{env}/riai/environment/base_url` | `https://devops03.app-coe.com` |
| `/{env}/riai/keycloak/external_url` | `https://devops03.app-coe.com/keycloak` |
| `/{env}/riai/keycloak/realm_url` | `https://devops03.app-coe.com/keycloak/realms/riai-sec` |
| `/{env}/riai/temporal/external_url` | `https://devops03.app-coe.com/temporal` |
| `/{env}/riai/milvus/external_url` | `https://devops03.app-coe.com/milvus` |
| `/{env}/riai/opa/external_url` | `https://devops03.app-coe.com/opa` |

### Job 3: Validate Health Endpoints (T-01.12)

Tests that services are accessible via derived URLs.

**What it validates:**
- HTTP connectivity to each service URL
- Health endpoint responses
- Proper SSL/TLS configuration

**Health Endpoints Tested:**

| Service | Endpoints |
|---------|-----------|
| Keycloak | `/`, `/health`, `/realms/master` |
| Temporal | `/`, `/api/v1/cluster-info` |
| Milvus | `/`, `/healthz` |
| OPA | `/`, `/health` |

**Expected Responses:**
- `200 OK` - Service healthy
- `301/302` - Redirect (service running)
- `401/403` - Auth required (service running)
- `000` - Connection failed

### Job 4: Validate Internal Cluster URLs (Full Test Only)

Validates internal Kubernetes service resolution.

**What it validates:**
- Kubernetes services exist in expected namespaces
- ClusterIP assigned
- Services discoverable within cluster

**Services Checked:**

| Namespace | Service | Port |
|-----------|---------|------|
| keycloak | keycloak | 8080 |
| keycloak | keycloak-headless | 8080 |
| temporal | temporal-frontend | 7233 |
| temporal | temporal-web | 8080 |
| milvus | milvus | 19530 |
| milvus | milvus-attu | 3000 |
| opa | opa | 8181 |

## Troubleshooting

### SSM Parameters Not Found

**Symptom:** `domain_name is not configured`

**Solution:**
1. Ensure foundation module has `domain_name` configured:
   ```hcl
   # aws/foundation/tfvars/base.tfvars
   domain_name  = "app-coe.com"
   enable_https = true
   ```
2. Re-run foundation workflow to create SSM parameters

### URL Pattern Mismatch

**Symptom:** `Expected 'https://devops03.app-coe.com/keycloak' but got 'https://old-url.com/keycloak'`

**Solution:**
1. The SSM parameter may have an old value
2. Re-run foundation workflow with correct `domain_name`
3. Verify `enable_https = true` in tfvars

### Connection Failed

**Symptom:** `Connection failed to https://devops03.app-coe.com/keycloak`

**Possible Causes:**
1. **DNS not configured** - Add DNS record for `{env}.{domain}`
2. **Service not deployed** - Run the service workflow first
3. **ALB not created** - Check foundation ALB outputs
4. **Security group blocks access** - Check ALB security group rules
5. **VPN required** - Connect to VPN if private endpoint

### Health Check Returns Unexpected Status

**Symptom:** `HTTP 502 Bad Gateway`

**Possible Causes:**
1. Service pods not running
2. Target group health check failing
3. Service misconfiguration

**Debug Steps:**
```bash
# Check pod status
kubectl get pods -n <namespace>

# Check service endpoints
kubectl get endpoints -n <namespace>

# Check ingress status
kubectl describe ingress -n <namespace>

# Check ALB target group health
aws elbv2 describe-target-health --target-group-arn <arn>
```

## Best Practices

1. **Run SSM validation first** - Use `ssm-only` test level to quickly verify URL derivation
2. **Run after foundation deployment** - SSM parameters are created by foundation module
3. **Check service deployment** - Services must be deployed before health checks pass
4. **Use specific environment** - Test the exact environment you're validating
5. **Review GitHub Summary** - Check workflow summary for detailed results

## Related Documentation

- [Dynamic URL Convention](dynamic-url-convention.md) - URL construction patterns
- [GitHub Environment Setup](github-environment-setup.md) - Environment configuration
- [OIDC Validation Guide](oidc-validation-guide.md) - AWS authentication testing
- [Security Model](security-model.md) - Security architecture

## Validation Checklist

### T-01.11: Test URL derivation in dev environment

- [ ] SSM parameter `/{env}/riai/environment/domain_name` exists
- [ ] SSM parameter `/{env}/riai/environment/base_url` follows pattern
- [ ] All service URLs derive correctly from base URL
- [ ] Keycloak realm URL includes `/realms/riai-sec`
- [ ] Run validation workflow with `ssm-only` test level

### T-01.12: Validate all services are accessible via derived URLs

- [ ] External URLs resolve (DNS configured)
- [ ] SSL/TLS certificates valid
- [ ] Keycloak health endpoint responds
- [ ] Temporal health endpoint responds  
- [ ] Milvus health endpoint responds
- [ ] OPA health endpoint responds
- [ ] Run validation workflow with `health-check` test level
- [ ] Internal Kubernetes services discoverable (full test)
