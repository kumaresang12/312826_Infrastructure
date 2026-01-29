# Project Structure

## Repository Organization

```
├── aws/                          # AWS infrastructure modules
│   ├── foundation/               # Core EKS infrastructure
│   ├── aurora/                   # Aurora PostgreSQL database
│   ├── keycloak/                 # Identity management service
│   ├── milvus/                   # Vector database service
│   ├── temporal/                 # Workflow engine service
│   ├── opa/                      # Policy engine service
│   └── hub/                      # Hub networking configuration
├── .github/                      # CI/CD workflows and environment configs
├── environments/                 # Environment-specific outputs
├── iam-policies/                 # IAM policy definitions
└── docs/                         # Architecture documentation
```

## Module Structure Pattern

Each AWS service module follows this consistent structure:

```
aws/<service>/
├── main.tf                       # Main configuration and backend
├── variables.tf                  # Input variable definitions
├── locals.tf                     # Local values and naming conventions
├── outputs.tf                    # Output definitions
├── versions.tf                   # Provider version constraints
├── ssm-inputs.tf                 # SSM parameters read from upstream
├── ssm-outputs.tf                # SSM parameters written for downstream
├── <service>-core.tf             # Service-specific resources
├── rai_specific.tf               # RAI-specific customizations
├── tfvars/                       # Environment-type configurations
│   ├── base.tfvars               # Common defaults
│   ├── sandbox.tfvars            # Sandbox/dev sizing
│   ├── development.tfvars        # Development environment
│   ├── test.tfvars               # Test environment
│   ├── performance.tfvars        # Performance testing
│   └── production.tfvars         # Production sizing
└── modules/                      # Reusable sub-modules
```

## Naming Conventions

### Resource Naming
Format: `${environment_name}-${client_id}[-${functional_identifier}][-${resource_type}]`

Examples:
- `devops03-riai-eks` (EKS cluster)
- `devops03-riai-marketplace-s3` (S3 bucket with functional identifier)
- `devops03-keycloak-tg` (Target group)

### Environment Variables
- `environment_name`: Short environment identifier (max 8 chars, e.g., devops03, prod01)
- `environment_type`: Environment category (sandbox, development, test, performance, production)
- `client_id`: Client identifier (max 4 chars, e.g., riai, boi)
- `product`: Product category (common, tools, connectors)

### Tags
All resources use consistent tagging:
```hcl
{
  EnvironmentName = var.environment_name
  EnvironmentType = var.environment_type
  ClientId        = var.client_id
  Product         = var.product
  Owner           = var.owner
  ManagedBy       = var.managed_by
}
```

## Configuration Management

### SSM Parameter Store Integration
- **Inputs**: Read network configuration from upstream pipelines
- **Outputs**: Write service configuration for downstream pipelines
- **Path Pattern**: `/riai/${environment_name}/${service}/<parameter>`

### Environment-Specific Configuration
- **base.tfvars**: Common settings for all environments
- **{env-type}.tfvars**: Environment-specific sizing and features
- **GitHub Environment Variables**: Runtime configuration (regions, accounts, etc.)

## File Conventions
- Use `.tf` extension for Terraform/OpenTofu files
- Use `tfvars/` directory for variable files
- Use `modules/` directory for reusable components
- Use `environments/` directory for deployment outputs
- Keep deprecated resources in `deprecated/` subdirectories