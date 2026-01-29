# Keycloak Realm Automation

This document describes the automated Keycloak realm and client configuration system for the RIAI platform.

## Overview

The Keycloak realm automation system provides:

1. **Automated Realm Creation**: Creates and configures the `riai-sec` realm via the Admin REST API
2. **Client Configuration**: Creates and manages OIDC clients (e.g., Temporal client)
3. **Secret Management**: Generates and stores client secrets in AWS SSM Parameter Store
4. **Idempotent Operations**: Safe to run multiple times without side effects

## Architecture

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                         Keycloak Realm Automation                           │
├─────────────────────────────────────────────────────────────────────────────┤
│                                                                             │
│  ┌────────────────────┐      ┌─────────────────┐      ┌─────────────────┐  │
│  │  Realm Templates   │      │   configure-    │      │    Keycloak     │  │
│  │  - riai-sec.json   │ ───► │   keycloak.sh   │ ───► │   Admin API     │  │
│  └────────────────────┘      └─────────────────┘      └────────┬────────┘  │
│                                                                  │          │
│  ┌────────────────────┐                                         │          │
│  │  Client Templates  │                                         │          │
│  │  - temporal.json   │ ─────────────────────────────────────►──┘          │
│  └────────────────────┘                                                     │
│                                                                             │
│  ┌────────────────────┐      ┌─────────────────┐                           │
│  │   Generated        │      │   AWS SSM       │                           │
│  │   Client Secret    │ ───► │   Parameter     │                           │
│  └────────────────────┘      │   Store         │                           │
│                              └────────┬────────┘                           │
│                                       │                                     │
│                              ┌────────▼────────┐                           │
│                              │    Temporal     │                           │
│                              │    (Consumer)   │                           │
│                              └─────────────────┘                           │
└─────────────────────────────────────────────────────────────────────────────┘
```

## Components

### 1. Realm Templates

Located at: `aws/keycloak/keycloak-config/realm-templates/`

#### riai-sec-realm.json

The main realm configuration template with:

- Security settings (brute force protection, password policy)
- Session timeouts and token lifespans
- Browser security headers
- SMTP configuration for email notifications
- Predefined roles:
  - `admin` - Full administrator access
  - `developer` - Read/write access to development resources
  - `viewer` - Read-only access
  - `temporal-admin` - Temporal workflow administration
  - `temporal-developer` - Temporal workflow development
  - `temporal-read` - Read-only Temporal access
- Predefined groups:
  - `/platform-admins` - Platform administrators
  - `/developers` - Development team
  - `/viewers` - Read-only users

### 2. Client Templates

Located at: `aws/keycloak/keycloak-config/client-templates/`

#### temporal-client.json

OIDC client configuration for Temporal:

- **Client ID**: `temporal`
- **Protocol**: OpenID Connect
- **Flows**: Authorization Code, Direct Access Grants, Service Account
- **Protocol Mappers**:
  - `realm-roles` - Maps realm roles to token claims
  - `groups` - Maps group membership to token claims
  - `username` - Maps username to `preferred_username`
  - `email` - Maps email to token claims

### 3. Configuration Script

Located at: `aws/keycloak/keycloak-config/configure-keycloak.sh`

A bash script that:

1. Obtains an admin access token from Keycloak
2. Creates or updates the realm from template
3. Creates or updates OIDC clients
4. Generates/retrieves client secrets
5. Outputs secrets for storage in SSM

**Environment Variables:**

| Variable | Required | Description |
|----------|----------|-------------|
| `KEYCLOAK_URL` | Yes | Base Keycloak URL |
| `KEYCLOAK_ADMIN` | Yes | Admin username |
| `KEYCLOAK_PASSWORD` | Yes | Admin password |
| `REALM_NAME` | Yes | Realm name (e.g., `riai-sec`) |
| `ENVIRONMENT_NAME` | Yes | Environment (e.g., `devops03`) |
| `ENVIRONMENT_BASE_URL` | Yes | Base URL (e.g., `https://devops03.app-coe.com`) |
| `REALM_DISPLAY_NAME` | No | Display name for realm |
| `SMTP_HOST` | No | SMTP server host |
| `SMTP_PORT` | No | SMTP port (default: 587) |
| `SMTP_FROM` | No | From email address |
| `TEMPORAL_CLIENT_ID` | No | Client ID (default: `temporal`) |
| `DRY_RUN` | No | Validate only, no changes |

### 4. Composite Action

Located at: `.github/actions/configure-keycloak/action.yml`

A GitHub Actions composite action that:

1. Validates inputs
2. Waits for Keycloak availability
3. Runs the configuration script
4. Outputs the client secret for SSM storage

**Inputs:**

| Input | Required | Description |
|-------|----------|-------------|
| `keycloak-url` | Yes | Keycloak base URL |
| `keycloak-admin` | Yes | Admin username |
| `keycloak-password` | Yes | Admin password |
| `realm-name` | No | Realm name (default: `riai-sec`) |
| `environment-name` | Yes | Environment name |
| `environment-base-url` | Yes | Base URL for environment |
| `temporal-client-id` | No | Temporal client ID |
| `dry-run` | No | Validate only mode |

**Outputs:**

| Output | Description |
|--------|-------------|
| `realm-url` | URL of the configured realm |
| `temporal-client-secret` | Generated client secret |
| `configuration-status` | Success or failure |

### 5. Terraform Resources

Located at: `aws/keycloak/keycloak-realm-automation.tf`

Terraform resources for:

- Realm configuration variables
- SSM parameters for client secrets
- OIDC endpoint URL parameters
- Outputs for downstream services

## Usage

### Workflow Integration

Add to the Keycloak deployment workflow after Keycloak is deployed:

```yaml
- name: Configure Keycloak Realm
  uses: ./.github/actions/configure-keycloak
  with:
    keycloak-url: ${{ env.KEYCLOAK_EXTERNAL_URL }}
    keycloak-admin: ${{ secrets.KEYCLOAK_ADMIN_USER }}
    keycloak-password: ${{ secrets.KEYCLOAK_ADMIN_PASSWORD }}
    realm-name: 'riai-sec'
    environment-name: ${{ inputs.environment }}
    environment-base-url: ${{ env.ENVIRONMENT_BASE_URL }}

- name: Store Client Secret in SSM
  run: |
    aws ssm put-parameter \
      --name "/${{ inputs.environment }}/riai/keycloak/temporal/client_secret" \
      --value "${{ steps.configure-realm.outputs.temporal-client-secret }}" \
      --type SecureString \
      --overwrite
```

### Manual Execution

```bash
# Set environment variables
export KEYCLOAK_URL="https://devops03.app-coe.com/keycloak"
export KEYCLOAK_ADMIN="admin"
export KEYCLOAK_PASSWORD="your-admin-password"
export REALM_NAME="riai-sec"
export ENVIRONMENT_NAME="devops03"
export ENVIRONMENT_BASE_URL="https://devops03.app-coe.com"

# Run configuration (dry run first)
export DRY_RUN="true"
./aws/keycloak/keycloak-config/configure-keycloak.sh

# Run actual configuration
export DRY_RUN="false"
./aws/keycloak/keycloak-config/configure-keycloak.sh
```

## SSM Parameters

The automation creates/updates these SSM parameters:

| Parameter Path | Type | Description |
|----------------|------|-------------|
| `/{env}/riai/keycloak/realm_name` | String | Realm name |
| `/{env}/riai/keycloak/realm_display_name` | String | Realm display name |
| `/{env}/riai/keycloak/temporal/client_id` | String | Temporal client ID |
| `/{env}/riai/keycloak/temporal/client_secret` | SecureString | Temporal client secret |
| `/{env}/riai/keycloak/oidc/issuer_url` | String | OIDC issuer URL |
| `/{env}/riai/keycloak/oidc/auth_url` | String | Authorization endpoint |
| `/{env}/riai/keycloak/oidc/token_url` | String | Token endpoint |
| `/{env}/riai/keycloak/oidc/jwks_url` | String | JWKS endpoint |
| `/{env}/riai/keycloak/oidc/logout_url` | String | Logout endpoint |

## Security Considerations

1. **Admin Credentials**: Store Keycloak admin credentials in GitHub Secrets
2. **Client Secrets**: Generated secrets are stored as SecureString in SSM
3. **Network Access**: The configuration script requires network access to Keycloak
4. **Audit Logging**: Admin events are logged in Keycloak

## Idempotency

All operations are idempotent:

- Realm creation: Checks if realm exists, creates or updates
- Client creation: Checks if client exists, creates or updates
- Secret handling: Existing secrets are preserved unless regeneration is requested

## Troubleshooting

### Keycloak Not Ready

The script waits for Keycloak availability. If it times out:

1. Check Keycloak pod status: `kubectl get pods -n keycloak`
2. Check Keycloak logs: `kubectl logs -n keycloak -l app=keycloak`
3. Verify ALB/Ingress configuration

### Authentication Failed

If admin authentication fails:

1. Verify admin credentials are correct
2. Check if admin user exists in master realm
3. Ensure the Keycloak URL is accessible

### Client Secret Not Generated

If the client secret output is empty:

1. Check if the client was created as a confidential client
2. Verify the client exists: Check Keycloak admin console
3. Run with `DRY_RUN=false` to enable actual changes

## Adding New Clients

To add a new OIDC client:

1. Create a JSON template in `client-templates/`
2. Update `configure-keycloak.sh` to call `create_or_update_client` for the new client
3. Add SSM parameters in `keycloak-realm-automation.tf`
4. Update the composite action inputs/outputs if needed

## Validation

A validation script is provided to verify the Keycloak configuration. This script tests:

- **T-04.16**: Realm creation and settings
- **T-04.17**: Temporal client configuration
- **T-04.18**: Client secret storage in SSM
- **T-04.19**: Idempotency of configuration operations

### Running Validation

```bash
# Set required environment variables
export KEYCLOAK_URL="https://devops03.app-coe.com/keycloak"
export KEYCLOAK_ADMIN="admin"
export KEYCLOAK_PASSWORD="your-admin-password"
export ENVIRONMENT_NAME="devops03"
export AWS_REGION="eu-west-1"

# Run validation (basic tests)
./aws/keycloak/keycloak-config/validate-keycloak.sh

# Run with idempotency testing (runs config script twice)
export TEST_IDEMPOTENCY="true"
./aws/keycloak/keycloak-config/validate-keycloak.sh
```

### Validation Output

The script provides detailed test results:

```
=============================================================================
  KEYCLOAK CONFIGURATION VALIDATION
=============================================================================

  Environment:        devops03
  Keycloak URL:       https://devops03.app-coe.com/keycloak
  Realm:              riai-sec
  Temporal Client:    temporal

=============================================================================
  T-04.16: Test Realm Creation
=============================================================================

[✓] Realm 'riai-sec' exists
[✓] Realm is enabled
[✓] Realm public endpoint is accessible (HTTP 200)
[✓] OpenID Connect discovery endpoint is valid

=============================================================================
  VALIDATION SUMMARY
=============================================================================

  Tests Passed:  12
  Tests Failed:  0
  Tests Skipped: 2

  ✓ All tests passed!
```

### CI/CD Integration

Add validation to the workflow after configuration:

```yaml
- name: Validate Keycloak Configuration
  env:
    KEYCLOAK_URL: ${{ steps.ssm.outputs.keycloak-url }}
    KEYCLOAK_ADMIN: 'admin'
    KEYCLOAK_PASSWORD: ${{ secrets.KEYCLOAK_ADMIN_PASSWORD }}
    ENVIRONMENT_NAME: ${{ inputs.environment }}
    AWS_REGION: ${{ vars.AWS_REGION }}
  run: |
    chmod +x aws/keycloak/keycloak-config/validate-keycloak.sh
    ./aws/keycloak/keycloak-config/validate-keycloak.sh
```
