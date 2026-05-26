# Temporal Deployment with OpenTofu

** Note ** To Be Updated after Postgres and Keycloak nstallation.

This directory contains OpenTofu (Terraform) scripts to automate the deployment of Temporal on AWS EKS, including:

- Temporal Helm chart installation
- Kubernetes namespace and services
- AWS Application Load Balancer integration (pending)
- Target groups and listener rules (pending)
- Route53 DNS records (pending)
- Temporal worker deployment (pending)

## Prerequisites

- OpenTofu or Terraform >= 1.0
- AWS CLI configured with appropriate credentials
- kubectl configured to access your EKS cluster
- An existing EKS cluster with worker nodes
- An existing Application Load Balancer  (pending)
- A Route53 hosted zone (pending)

## Directory Structure

```
temporal/
├── main.tf              # Main configuration and providers
├── temporal-core.tf     # Temporal Helm release and resources
├── keycloak-client.tf   # Keycloak OIDC client creation
├── ssm-inputs.tf        # SSM parameter inputs
├── ssm-outputs.tf       # SSM parameter outputs
├── variables.tf         # Input variables
├── outputs.tf           # Output values
├── README.md            # This file
└── environments/        # Environment dependant variables
    └── terraform.tfvars # Module outputs
```

## Configuration

The `variables.tf` file contains all the configuration with hardcoded defaults based on your current setup:

You can override these values by:
1. Modifying the default values in `variables.tf`
2. Using a `terraform.tfvars` file from the `environments/` directory
3. Passing variables via command line: `-var="vpc_id=vpc-xxxxx"`

## Usage

### 1. Initialize OpenTofu

```bash
cd temporal
tofu init
```

Or with Terraform:

```bash
terraform init
```

### 2. Review the Plan

```bash
tofu plan
```

### 3. Apply the Configuration

```bash
tofu apply
```

Review the changes and type `yes` to confirm.

### 4. Post-Deployment Steps (pending)

After the deployment completes, you need to register the default namespace:

```bash
# Get the admin tools pod
kubectl get pods -n temporal -l app.kubernetes.io/component=admintools

# Register the default namespace
kubectl exec -it $(kubectl get pods -n temporal -l app.kubernetes.io/component=admintools -o jsonpath="{.items[0].metadata.name}") -n temporal -- tctl --namespace default namespace register
```

Or use the provided script:

```bash
./scripts/register-namespace.sh
```

### 5. Verify the Deployment (pending)

```bash
# Check all pods are running
kubectl get pods -n temporal

# Check the Temporal Web service
kubectl get svc -n temporal | grep web

# Access Temporal Web UI
echo "Temporal Web UI: https://temporal-dev.app-coe.com"
```

## Outputs (pending)

After successful deployment, you'll see:

- `temporal_web_url`: URL to access the Temporal Web UI
- `temporal_frontend_service`: Internal service endpoint for workers
- `temporal_namespace`: Kubernetes namespace
- `target_group_arn`: ARN of the target group
- `alb_listener_rule_arn`: ARN of the listener rule

## Components Deployed

### 1. Kubernetes Resources

- **Namespace**: `temporal-<environment`
- **Helm Release**: `riai-temporal`
  - Temporal Server (1 replica)
  - Cassandra (1 node without persistence)
  - Elasticsearch (1 replica)
  - Admin tools
  - Web UI with Keycloak authentication (pending)

### 2. AWS Resources (pending)

- **Target Group**: `eks-temporal-web-dev`
  - Registers EKS worker nodes
  - Health checks on NodePort
- **ALB Listener Rule**: Priority 16
  - Host header: `temporal-dev.app-coe.com`
  - Forwards to target group
- **Route53 Record**: A record alias to ALB

### 3. Temporal Worker (pending)

- **Deployment**: `temporal-worker`
  - Pulls image from ECR
  - Connects to Temporal frontend service
  - Uses task queue: `my-task-queue`

## Customization

### Keycloak Integration

Temporal uses Keycloak for OIDC authentication. This module creates its own Keycloak OIDC client using the `keycloak/keycloak` OpenTofu provider.

**Architecture:**
- The Keycloak pipeline stores admin credentials in SSM for downstream services
- The Temporal pipeline reads these credentials and creates its own OIDC client
- The client secret is managed by the Temporal pipeline, not Keycloak

**Required SSM Parameters (from Keycloak pipeline):**
- `/${environment}/riai/keycloak/external_url` - Keycloak base URL
- `/${environment}/riai/keycloak/admin_user` - Admin username
- `/${environment}/riai/keycloak/admin_password` - Admin password (SecureString)
- `/${environment}/riai/keycloak/realm_name` - Realm name

**Created SSM Parameters (by Temporal pipeline):**
- `/${environment}/riai/temporal/keycloak/client_id` - OIDC client ID
- `/${environment}/riai/temporal/keycloak/client_secret` - OIDC client secret (SecureString)

This approach means:
- ✅ Each service manages its own Keycloak client
- ✅ Services can be deployed optionally without requiring placeholder clients
- ✅ Better separation of concerns between services
- ✅ Client lifecycle tied to the service that uses it

The Keycloak client is defined in [keycloak-client.tf](keycloak-client.tf) with:
- Standard OIDC configuration
- Protocol mappers for realm-roles, groups, username, and email

Other Keycloak settings can be customized:

```hcl
variable "keycloak_realm_url" {
  default = "https://your-keycloak.example.com/realms/your-realm"
}

variable "keycloak_client_id" {
  default = "temporal"
}
```

### Scaling Resources (pending)

Modify these variables:

```hcl
variable "cassandra_storage_size" {
  default = "10Gi"  # Increase storage
}

variable "temporal_worker_replicas" {
  default = 3  # Scale workers
}
```

### Using with Existing Infrastructure

When integrating with your main infrastructure code:

1. Remove the hardcoded defaults from `variables.tf`
2. Pass the values from your main configuration:

```hcl
module "temporal" {
  source = "./deployment/temporal"
  
  vpc_id              = module.vpc.vpc_id
  eks_cluster_name    = module.eks.cluster_name
  eks_node_instance_ids = module.eks.node_instance_ids
  alb_listener_arn    = module.alb.listener_arn
  # ... other variables
}
```

## Troubleshooting

### Pod Initialization Issues

If schema job fails after cluster restart:

```bash
# The schema job is automatically managed by Helm
# If needed, you can manually trigger it
helm upgrade riai-temporal temporal \
  --repo https://go.temporal.io/helm-charts \
  --namespace temporal \
  --reuse-values
```

### Target Group Health Checks

If targets are unhealthy:

1. Check NodePort is accessible:
```bash
kubectl get svc riai-temporal-web -n temporal
```

2. Verify security groups allow traffic on NodePort
3. Check pod logs:
```bash
kubectl logs -n temporal -l app.kubernetes.io/component=web
```

### DNS Resolution

If domain doesn't resolve:

```bash
# Check Route53 record
aws route53 list-resource-record-sets \
  --hosted-zone-id Z2KCK2XN2QRSX0 \
  --query "ResourceRecordSets[?Name=='temporal-dev.app-coe.com.']"

# Check ALB
nslookup eks-alb-application-dev-1451278397.us-east-1.elb.amazonaws.com
```

### StatefulSet Immutable Field Errors

If you encounter errors like:
```
Error: cannot patch "elasticsearch-master" with kind StatefulSet: 
StatefulSet.apps "elasticsearch-master" is invalid: spec: Forbidden
```

**⚠️ Important:** Never change `elasticsearch_storage_size` via Terraform after initial deployment. 

## Cleanup

To destroy all resources:

```bash
tofu destroy
```

**Warning**: This will delete:
- All Temporal data in Cassandra
- The namespace and all pods
- Target groups and listener rules
- Route53 records

Persistent volumes may need manual cleanup:

```bash
kubectl get pvc -n temporal
kubectl delete pvc -n temporal --all
```

## Integration Example

Example of integrating this module into a larger infrastructure:

```hcl
# main.tf in your root infrastructure
module "vpc" {
  source = "./modules/vpc"
  # ...
}

module "eks" {
  source = "./modules/eks"
  vpc_id = module.vpc.vpc_id
  # ...
}

module "alb" {
  source = "./modules/alb"
  vpc_id = module.vpc.vpc_id
  # ...
}

module "temporal" {
  source = "./deployment"
  
  vpc_id                 = module.vpc.vpc_id
  eks_cluster_name       = module.eks.cluster_name
  eks_node_instance_ids  = module.eks.node_instance_ids
  alb_listener_arn       = module.alb.listener_arn
  alb_dns_name           = module.alb.dns_name
  alb_hosted_zone_id     = module.alb.zone_id
  route53_hosted_zone_id = module.route53.zone_id
  
  depends_on = [
    module.eks,
    module.alb
  ]
}
```

## Notes

- The Helm chart installation takes approximately 10-15 minutes
- Cassandra initialization can take several minutes
- The first apply may timeout; this is normal - run `tofu apply` again
- NodePort is dynamically assigned by Kubernetes and captured in the target group
- Worker image must be available in ECR before deployment

## Support

For issues related to:
- **Temporal**: https://docs.temporal.io/
- **Helm Chart**: https://github.com/temporalio/helm-charts
- **OpenTofu**: https://opentofu.org/docs/
