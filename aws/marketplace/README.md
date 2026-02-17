# Marketplace Module

This OpenTofu module creates the Keycloak OIDC client configuration for the Marketplace application.

## Overview

The Marketplace module is a lightweight module that only creates a Keycloak public client for the Marketplace SPA (Single Page Application). It does NOT deploy any Kubernetes resources.

## Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                        Keycloak Realm                           │
│                                                                 │
│  ┌──────────────────────────────────────────────────────────┐  │
│  │           marketplace-public-client                       │  │
│  │                                                          │  │
│  │  • Type: PUBLIC (no client secret)                       │  │
│  │  • PKCE: Required (S256)                                 │  │
│  │  • Flows: Authorization Code, Implicit                   │  │
│  │  • Token Mappers: roles, groups, username, email         │  │
│  └──────────────────────────────────────────────────────────┘  │
│                                                                 │
└─────────────────────────────────────────────────────────────────┘
```

## Prerequisites

This module requires the following to be deployed first:

1. **Foundation** - VPC, networking
2. **Aurora** - PostgreSQL database (for Keycloak)
3. **Keycloak** - Identity provider with realm created

### Required SSM Parameters

The following SSM parameters must exist (created by the Keycloak pipeline):

| Parameter Path | Description |
|----------------|-------------|
| `/{env}/riai/keycloak/external_url` | Keycloak external URL |
| `/{env}/riai/keycloak/admin_user` | Keycloak admin username |
| `/{env}/riai/keycloak/admin_password` | Keycloak admin password (encrypted) |
| `/{env}/riai/keycloak/realm_name` | Keycloak realm name |

## Resources Created

### Keycloak Resources

| Resource | Description |
|----------|-------------|
| `keycloak_openid_client.marketplace` | Public OIDC client for Marketplace SPA |
| `keycloak_openid_user_client_role_protocol_mapper` | Maps user roles to ID/access tokens |
| `keycloak_openid_group_membership_protocol_mapper` | Maps group memberships to tokens |
| `keycloak_openid_user_attribute_protocol_mapper` (username) | Maps username to tokens |
| `keycloak_openid_user_attribute_protocol_mapper` (email) | Maps email to tokens |

### SSM Parameters (Outputs)

| Parameter Path | Description |
|----------------|-------------|
| `/{env}/riai/marketplace/keycloak/client_id` | Marketplace Keycloak client ID |
| `/{env}/riai/marketplace/keycloak/realm` | Keycloak realm name |
| `/{env}/riai/marketplace/keycloak/url` | Keycloak external URL |

## Client Configuration

### Access Type

The client uses **PUBLIC** access type, which means:
- No client secret is required
- Suitable for browser-based SPAs
- Requires PKCE for enhanced security

### PKCE (Proof Key for Code Exchange)

PKCE is **required** with the S256 code challenge method. This provides additional security for public clients by:
- Preventing authorization code interception attacks
- Eliminating the need for a client secret

### Redirect URIs

The client is configured with:
- `https://marketplace.{domain}/*` - Production redirect
- `http://localhost:*/*` - Local development redirect

## Usage

### Running the Workflow

1. Navigate to **Actions** > **OT Marketplace AWS Deployment**
2. Select the target environment (e.g., `devops01`)
3. Choose the stage:
   - `plan` - Preview changes
   - `apply` - Create/update resources
   - `destroy` - Remove resources

### Frontend Integration

Configure your frontend application with:

```javascript
const keycloakConfig = {
  url: '<keycloak_url>',           // From SSM: /{env}/riai/marketplace/keycloak/url
  realm: '<realm_name>',           // From SSM: /{env}/riai/marketplace/keycloak/realm
  clientId: 'marketplace-public-client' // From SSM: /{env}/riai/marketplace/keycloak/client_id
};

// Using keycloak-js
import Keycloak from 'keycloak-js';

const keycloak = new Keycloak(keycloakConfig);

// Initialize with PKCE
keycloak.init({
  onLoad: 'check-sso',
  pkceMethod: 'S256'
});
```

## Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `environment_name` | Environment identifier | Required |
| `environment_type` | Environment type (sandbox/development/production) | `"development"` |
| `aws_region` | AWS region | `"us-east-1"` |
| `domain_name` | Base domain name | `"riai.rockwellautomation.com"` |
| `keycloak_client_id` | Keycloak client ID | `"marketplace-public-client"` |

## Outputs

| Output | Description |
|--------|-------------|
| `keycloak_client_id` | Keycloak client ID |
| `keycloak_realm` | Keycloak realm name |
| `keycloak_url` | Keycloak external URL |
| `keycloak_issuer_url` | Full OIDC issuer URL |
| `marketplace_url` | Marketplace application URL |

## Dependencies

This module depends on:
- `keycloak` - Must be deployed first to create the realm and provide admin credentials

## Troubleshooting

### Connection Refused to Keycloak

If the workflow fails with connection errors:
1. Verify Keycloak is running: Check the Keycloak pods in EKS
2. Verify the external URL is accessible from the GitHub runner
3. Check the ALB ingress rules allow traffic from GitHub Actions IPs

### Invalid Credentials

If authentication fails:
1. Verify the admin credentials in SSM are correct
2. Ensure the Keycloak admin user has realm-admin privileges
