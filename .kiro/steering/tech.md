# Technology Stack

## Infrastructure as Code
- **OpenTofu**: v1.10.6+ (Terraform-compatible) for infrastructure provisioning
- **AWS Provider**: For AWS resource management
- **Helm Provider**: For Kubernetes application deployment

## Cloud Platform
- **AWS**: Primary cloud provider
- **Kubernetes**: Container orchestration via Amazon EKS
- **PostgreSQL**: Database engine via Aurora Serverless v2

## CI/CD Pipeline
- **GitHub Actions**: Automated deployment workflows
- **Environment-based Configuration**: Separate tfvars files per environment type
- **SSM Parameter Store**: Configuration sharing between pipeline stages

## Common Commands

### OpenTofu Operations
```bash
# Initialize backend
tofu init -backend-config="bucket=<state-bucket>" -backend-config="key=<app>_<env>.tfstate"

# Plan deployment
tofu plan -var-file="tfvars/base.tfvars" -var-file="tfvars/<env-type>.tfvars" -out=tfplan

# Apply changes
tofu apply tfplan

# Destroy infrastructure
tofu destroy -var-file="tfvars/base.tfvars" -var-file="tfvars/<env-type>.tfvars"
```

### AWS EKS Access
```bash
# Configure kubectl
aws eks update-kubeconfig --name <cluster-name> --region <region>

# Verify cluster access
kubectl get nodes
kubectl get pods -A
```

### Helm Operations
```bash
# List installed releases
helm list -A

# Check release values
helm get values -n <namespace> <release-name>
```

## Environment Types
- **sandbox**: Development/testing with minimal resources
- **development**: Development environment with moderate sizing
- **test**: Testing environment
- **performance**: Performance testing with production-like sizing
- **production**: Production environment with full redundancy

## Testing
- Use nginx deployment with ALB ingress for infrastructure validation
- Property-based testing for correctness validation
- Automated verification of EKS cluster status and connectivity