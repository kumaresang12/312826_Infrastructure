# URL Subdomain Configuration

## Overview

The `url_subdomain` variable allows you to **decouple the external URL** from the internal environment identifier.

This is useful for:
- ✅ Blue-Green deployments
- ✅ Custom vanity URLs
- ✅ Multi-tenant environments
- ✅ Testing different URL schemes without renaming resources

---

## How It Works

### Default Behavior (No url_subdomain set)

```hcl
environment_name = "devops20"
domain_name      = "reinventionai.accenture.com"
url_subdomain    = ""  # Not set
```

**Result:**
```
External URL:     https://devops20.reinventionai.accenture.com/litellm/ui
SSM Path:         /devops20/riai/litellm/...
AWS Resources:    devops20-litellm-tg, devops20-litellm-irsa
Tags:             EnvironmentName: devops20
```

---

### With url_subdomain Set

```hcl
environment_name = "devops20"
domain_name      = "reinventionai.accenture.com"
url_subdomain    = "devops20_bg"  # Custom subdomain
```

**Result:**
```
External URL:     https://devops20_bg.reinventionai.accenture.com/litellm/ui  ⬅️ Changed!
SSM Path:         /devops20/riai/litellm/...                                   ⬅️ Unchanged
AWS Resources:    devops20-litellm-tg, devops20-litellm-irsa                  ⬅️ Unchanged
Tags:             EnvironmentName: devops20                                    ⬅️ Unchanged
```

---

## Usage Examples

### Example 1: Blue-Green Deployment

Deploy a "green" environment with a different URL while keeping the same infrastructure:

```hcl
# terraform.tfvars (or pass via GitHub Actions)
environment_name = "devops20"
url_subdomain    = "devops20_bg"
domain_name      = "reinventionai.accenture.com"
```

**URLs:**
- Blue (old):  `https://devops20.riai-le.accenture.com/litellm/ui`
- Green (new): `https://devops20_bg.reinventionai.accenture.com/litellm/ui`

Both use the **same** AWS resources and SSM parameters!

---

### Example 2: Testing New Domain

Test a new domain without changing resource names:

```hcl
environment_name = "devops20"
url_subdomain    = "litellm-test"
domain_name      = "reinventionai.accenture.com"
```

**Result:**
```
External URL: https://litellm-test.reinventionai.accenture.com/litellm/ui
```

---

### Example 3: Multi-Tenant Setup

Use the same environment for multiple tenants:

```hcl
environment_name = "shared01"
url_subdomain    = "tenant-acme"
domain_name      = "reinventionai.accenture.com"
```

**Result:**
```
External URL: https://tenant-acme.reinventionai.accenture.com/litellm/ui
```

---

## MCP Server URL Placeholders

When configuring MCP servers, you can use three placeholders:

```hcl
litellm_mcp_servers = {
  my_service = {
    transport = "http"
    url       = "https://${url_subdomain}.${domain_name}/api/mcp"
    #                    ^^^^^^^^^^^^^^^^  ^^^^^^^^^^^^^^
    #                    Uses url_subdomain (not environment_name!)
  }
}
```

### Available Placeholders:

| Placeholder          | Description                          | Example Value          |
|---------------------|--------------------------------------|------------------------|
| `${environment_name}` | Internal environment ID              | `devops20`            |
| `${url_subdomain}`   | External URL subdomain               | `devops20_bg`         |
| `${domain_name}`     | Domain name                          | `reinventionai.accenture.com` |

**Use Case:**
- Use `${url_subdomain}` for **external** URLs
- Use `${environment_name}` for **internal** resources

---

## GitHub Actions Configuration

### Option 1: Via Environment Variable

1. Go to: **Settings → Environments → devops20 → Variables**
2. Add new variable:
   ```
   Name:  URL_SUBDOMAIN
   Value: devops20_bg
   ```

3. Update workflow to pass the variable:
   ```yaml
   additional-vars: |
     domain_name=${{ vars.DOMAIN_NAME }}
     url_subdomain=${{ vars.URL_SUBDOMAIN }}
   ```

### Option 2: Via Workflow Input

```yaml
workflow_dispatch:
  inputs:
    url_subdomain:
      description: 'URL Subdomain (optional, defaults to environment name)'
      required: false
      type: string
      default: ''
```

---

## DNS Configuration

After setting `url_subdomain`, create the corresponding DNS record:

```bash
# Example: url_subdomain = "devops20_bg"
# Create DNS record:
devops20_bg.reinventionai.accenture.com → [ALB DNS Name]

# Get ALB DNS Name:
aws elbv2 describe-load-balancers \
  --region us-east-1 \
  --query "LoadBalancers[?contains(LoadBalancerName, 'devops20')].DNSName" \
  --output text
```

---

## Terraform Outputs

The external URL is available in:

### Terraform Output:
```hcl
output "litellm_external_url" {
  value = "https://devops20_bg.reinventionai.accenture.com/litellm/ui"
}
```

### SSM Parameter:
```bash
aws ssm get-parameter \
  --name "/devops20/riai/litellm/external_url" \
  --query "Parameter.Value" \
  --output text

# Output: https://devops20_bg.reinventionai.accenture.com/litellm/ui
```

---

## Important Notes

### ⚠️ What Changes:
- ✅ External URLs (ALB access)
- ✅ SSM Parameter: `/devops20/riai/litellm/external_url`
- ✅ Terraform Outputs

### ✅ What Stays the Same:
- ✅ SSM Parameter paths (`/devops20/riai/...`)
- ✅ AWS Resource names (`devops20-litellm-tg`)
- ✅ Kubernetes resources (namespaces, deployments)
- ✅ Tags (`EnvironmentName: devops20`)

---

## Validation

After applying changes, verify:

```bash
# 1. Check Terraform output
tofu output litellm_external_url

# 2. Check SSM Parameter
aws ssm get-parameter \
  --name "/devops20/riai/litellm/external_url" \
  --query "Parameter.Value"

# 3. Test external URL
curl -I https://devops20_bg.reinventionai.accenture.com/litellm/health

# 4. Verify DNS resolution
nslookup devops20_bg.reinventionai.accenture.com
```

---

## Rollback

To revert to using `environment_name` as the subdomain:

```hcl
# Remove or set to empty
url_subdomain = ""
```

Then re-apply Terraform.

---

## FAQ

### Q: Can I use underscores in subdomains?
**A:** Technically underscores (`_`) are not valid in DNS hostnames according to RFC. Use hyphens (`-`) instead:
```
✅ Good: devops20-bg.reinventionai.accenture.com
❌ Bad:  devops20_bg.reinventionai.accenture.com (may cause issues)
```

**A:** It depends:
- If you set `url_subdomain` explicitly, only LiteLLM needs to be redeployed.
- If you rely on the Foundation-provided SSM parameter (`/${environment_name}/riai/environment/subdomain_name`), run the Foundation pipeline once first to create/update it.
- Other services only need redeploy if they construct external URLs themselves and do not solely rely on the Foundation `base_url` value.

### Q: What happens to the old URL?
**A:** The old URL continues to work if you keep the DNS record. You can run both in parallel!

---

## Support

For issues or questions:
- 📖 See main documentation: [litellm-domain-migration-devops20.md](../docs/litellm-domain-migration-devops20.md)
- 🐛 GitHub Issues: [312826_Infrastructure](https://github.com/Accenture-NEU/312826_Infrastructure/issues)
