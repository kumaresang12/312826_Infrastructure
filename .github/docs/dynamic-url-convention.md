# Dynamic URL Construction Convention

This document describes the dynamic URL construction system used across all infrastructure modules.

## Overview

All service URLs are automatically derived from the environment name and a configurable base domain name, eliminating the need for hardcoded URLs and ensuring consistency across all environments.

## URL Pattern

```
https://{environment_name}.{domain_name}/{service}
```

### Examples

| Environment | Service | URL |
|-------------|---------|-----|
| devops03 | Keycloak | `https://devops03.app-coe.com/keycloak` |
| devops03 | Temporal | `https://devops03.app-coe.com/temporal` |
| devops03 | Milvus | `https://devops03.app-coe.com/milvus` |
| devops03 | OPA | `https://devops03.app-coe.com/opa` |
| prod01 | Keycloak | `https://prod01.app-coe.com/keycloak` |
| prod01 | Temporal | `https://prod01.app-coe.com/temporal` |

## Configuration

### Foundation Module

The base domain name is configured in the foundation module and propagated to all downstream services via SSM Parameter Store.

#### Variables (in `aws/foundation/variables.tf`)

```hcl
variable "domain_name" {
  description = "Base domain name for URL construction"
  type        = string
  default     = ""
}

variable "enable_https" {
  description = "Whether to use HTTPS for derived URLs"
  type        = bool
  default     = true
}
```

#### Configuration (in `aws/foundation/tfvars/base.tfvars`)

```hcl
# Dynamic URL Configuration
domain_name  = "app-coe.com"
enable_https = true
```

### Downstream Modules

Downstream modules (Keycloak, Temporal, Milvus, OPA) automatically read the domain configuration from SSM Parameter Store.

#### Variables Available in Each Module

```hcl
variable "domain_name" {
  description = "Base domain name for URL construction. If not provided, reads from SSM."
  type        = string
  default     = ""
}

variable "use_ssm_domain" {
  description = "Whether to read domain_name from SSM Parameter Store"
  type        = bool
  default     = true
}

variable "enable_https" {
  description = "Whether to use HTTPS for derived URLs"
  type        = bool
  default     = true
}
```

## SSM Parameters

The foundation module writes the following SSM parameters:

| Parameter Path | Description | Example Value |
|----------------|-------------|---------------|
| `/{env}/riai/environment/domain_name` | Base domain name | `app-coe.com` |
| `/{env}/riai/environment/base_url` | Base URL for environment | `https://devops03.app-coe.com` |
| `/{env}/riai/keycloak/external_url` | Keycloak external URL | `https://devops03.app-coe.com/keycloak` |
| `/{env}/riai/keycloak/realm_url` | Keycloak realm URL | `https://devops03.app-coe.com/keycloak/realms/riai-sec` |
| `/{env}/riai/temporal/external_url` | Temporal external URL | `https://devops03.app-coe.com/temporal` |
| `/{env}/riai/milvus/external_url` | Milvus external URL | `https://devops03.app-coe.com/milvus` |
| `/{env}/riai/opa/external_url` | OPA external URL | `https://devops03.app-coe.com/opa` |

## Derived URLs

### Keycloak URLs

| Local Variable | Purpose | Example |
|----------------|---------|---------|
| `keycloak_external_url` | Browser access | `https://devops03.app-coe.com/keycloak` |
| `keycloak_realm_url` | OIDC configuration | `https://devops03.app-coe.com/keycloak/realms/riai-sec` |

### Temporal URLs

| Local Variable | Purpose | Example |
|----------------|---------|---------|
| `temporal_external_url` | Browser access | `https://devops03.app-coe.com/temporal` |
| `temporal_sso_callback_url` | SSO callback | `https://devops03.app-coe.com/temporal/auth/sso/callback` |
| `keycloak_realm_url` | OIDC provider | `https://devops03.app-coe.com/keycloak/realms/riai-sec` |

### Milvus URLs

| Local Variable | Purpose | Example |
|----------------|---------|---------|
| `milvus_external_url` | API access | `https://devops03.app-coe.com/milvus` |

### OPA URLs

| Local Variable | Purpose | Example |
|----------------|---------|---------|
| `opa_external_url` | API access | `https://devops03.app-coe.com/opa` |

## Usage in Terraform

### Reading URLs from SSM (Downstream Modules)

Downstream modules automatically read the domain configuration:

```hcl
# SSM data source (in ssm-inputs.tf)
data "aws_ssm_parameter" "domain_name" {
  count = var.use_ssm_domain && var.domain_name == "" ? 1 : 0
  name  = "${local.ssm_prefix}/environment/domain_name"
}

# Local variable derivation
locals {
  resolved_domain_name = (
    var.domain_name != "" 
    ? var.domain_name 
    : (var.use_ssm_domain ? try(data.aws_ssm_parameter.domain_name[0].value, "") : "")
  )
  
  environment_base_url = (
    local.resolved_domain_name != ""
    ? "https://${var.environment_name}.${local.resolved_domain_name}"
    : ""
  )
  
  service_external_url = local.resolved_domain_name != "" 
    ? "${local.environment_base_url}/service" 
    : ""
}
```

### Overriding Domain Name

You can override the domain name in any module:

```hcl
# Via tfvars
domain_name    = "custom-domain.com"
use_ssm_domain = false

# Or via command line
terraform apply -var="domain_name=custom-domain.com" -var="use_ssm_domain=false"
```

## URL Resolution Priority

For each module, URLs are resolved in the following order:

1. **Explicit variable** - If `domain_name` is set directly in tfvars
2. **SSM Parameter** - If `use_ssm_domain=true` and domain_name is empty, reads from SSM
3. **Empty** - If neither is configured, URL outputs will be empty strings

## Outputs

Each module exposes URL-related outputs:

```hcl
output "domain_name" {
  description = "Base domain name used for URL construction"
  value       = local.resolved_domain_name
}

output "service_external_url" {
  description = "External URL for service access"
  value       = local.service_external_url
}
```

## Best Practices

1. **Configure once in Foundation** - Set `domain_name` in `aws/foundation/tfvars/base.tfvars`
2. **Use SSM for downstream modules** - Leave `use_ssm_domain=true` (default) in all downstream modules
3. **Environment-specific domains** - Override in environment-specific tfvars if needed
4. **HTTPS by default** - Only set `enable_https=false` for local development

## Migration Guide

### Migrating from Hardcoded URLs

1. Add `domain_name` to foundation module configuration
2. Deploy foundation module to create SSM parameters
3. Deploy downstream modules - they will automatically pick up URLs from SSM
4. Remove any hardcoded URLs from tfvars

### Before Migration

```hcl
# Old: Hardcoded URL
keycloak_realm_url = "https://devops03.app-coe.com/keycloak/realms/riai-sec"
```

### After Migration

```hcl
# New: Automatically derived from domain_name
# Just ensure foundation has domain_name configured
# Keycloak realm URL is derived automatically
use_keycloak_ssm = true
```

## Validation

To validate the dynamic URL system is working correctly, use the validation workflow:

1. Go to **Actions** → **Test Dynamic URL Validation**
2. Select your environment
3. Choose test level (`ssm-only`, `health-check`, or `full`)

For detailed validation procedures, see [URL Validation Guide](url-validation-guide.md).

## Related Documentation

- [URL Validation Guide](url-validation-guide.md)
- [GitHub Environment Setup Guide](github-environment-setup.md)
- [Security Model](security-model.md)
- [NAMING_STANDARDS.md](../../NAMING_STANDARDS.md)
