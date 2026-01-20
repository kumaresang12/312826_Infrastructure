# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

This is an Infrastructure as Code (IaC) repository for deploying AWS cloud infrastructure using Terraform/OpenTofu. The repository focuses on:
- AWS EKS (Elastic Kubernetes Service) clusters
- Temporal workflow platform deployment
- Hub networking infrastructure

## Technology Stack

- **IaC Tool**: OpenTofu (preferred) or Terraform 1.0+
- **Cloud Provider**: AWS
- **Kubernetes**: EKS with Helm deployments
- **Required Providers**:
  - `hashicorp/aws` ~> 5.0
  - `hashicorp/kubernetes` >= 2.25 (temporal), ~> 2.0 (eks)
  - `hashicorp/helm` ~> 2.12 (temporal), ~> 2.0 (eks)
  - `gavinbunney/kubectl` ~> 1.14 (temporal only)

## Repository Structure

The repository is organized into three main deployment areas:

### aws/eks/
Complete EKS cluster infrastructure with supporting services:
- **Modules**: vpc, subnets, networking, vpc_endpoints, eks, aurora, efs, helm_addons
- **Key Features**:
  - Multi-AZ VPC with 3 subnet types (EKS, Gateway, SQL)
  - EKS cluster with managed node groups
  - Aurora PostgreSQL database
  - EFS filesystem with CSI driver
  - Helm add-ons: AWS Load Balancer Controller, cert-manager, Cluster Autoscaler
- **Deployment**: Uses environment-specific tfvars in `environments/coe_test/`

### aws/temporal/
Temporal workflow platform deployment on existing EKS:
- **Components**: Temporal server, Cassandra, Elasticsearch, Admin tools
- **Dependencies**: Requires existing EKS cluster
- **Namespace**: Configurable via `temporal_namespace` + `environment` variables
- **Deployment**: Uses tfvars in `environments/`

### aws/hub/
Hub networking infrastructure (similar modular structure to EKS)

## Common Commands

### Initial Setup
```bash
# Initialize Terraform/OpenTofu
tofu init
# OR
terraform init
```

### Planning and Applying Changes

**For EKS:**
```bash
cd aws/eks
tofu plan -var-file="environments/coe_test/coe/terraform.tfvars"
tofu apply -var-file="environments/coe_test/coe/terraform.tfvars"
```

**For Temporal:**
```bash
cd aws/temporal
tofu plan
tofu apply
```

### Destroying Resources
```bash
tofu destroy -var-file="environments/coe_test/coe/terraform.tfvars"
```

### Kubernetes Operations

**Configure kubectl access to EKS:**
```bash
aws eks update-kubeconfig --name <cluster-name> --region <region> --profile <profile>
```

**Common kubectl commands:**
```bash
kubectl get nodes
kubectl get pods -A
kubectl get pods -n temporal
kubectl logs -n temporal <pod-name>
kubectl describe pod -n temporal <pod-name>
```

**Helm operations:**
```bash
helm list -A
helm uninstall <release-name> -n <namespace>
```

## Architecture Details

### EKS Infrastructure Pattern

The EKS deployment follows a strict modular pattern with dependencies:
1. **VPC** → Creates base network (DNS hostnames/support enabled)
2. **Subnets** → Creates 3 types with automatic Kubernetes tagging:
   - EKS subnets (private): `kubernetes.io/role/internal-elb=1`
   - Gateway subnets (public): `kubernetes.io/role/elb=1`
   - SQL subnets (private): For RDS/Aurora
   - All tagged with: `kubernetes.io/cluster/<cluster-name>=shared`
3. **Networking** → IGW, NAT Gateway, Route Tables
4. **VPC Endpoints** → Private connectivity (EC2, ECR, EKS, S3, STS, Logs)
5. **EKS** → Cluster + Node Groups + Add-ons (CoreDNS, kube-proxy, VPC CNI, EBS CSI, EFS CSI)
6. **Aurora** (optional) → PostgreSQL in SQL subnets
7. **EFS** (optional) → Filesystem in EKS subnets
8. **Helm Add-ons** (commented out in main.tf) → AWS LB Controller, cert-manager, Cluster Autoscaler

### Temporal Deployment Pattern

Temporal connects to existing EKS and deploys via Kubernetes/Helm providers:
- Uses data sources to fetch EKS cluster info
- Configures providers with cluster endpoint and auth token
- Deploys Temporal components to dedicated namespace
- See [aws/temporal/QUICKSTART.md](aws/temporal/QUICKSTART.md) for deployment steps

### Security Group Configuration

**EKS Cluster Security Group** (managed + additional rules):
- Ingress: 443, 9443, 10250 from VPC CIDR
- Egress: 443, 80, 53 (TCP/UDP) to internet

**EKS Additional Security Group**:
- Ingress: 443, 8443 from VPC CIDR
- Egress: 443, 80, 53 (TCP/UDP) to internet

## Variable Configuration

Variables are defined in `variables.tf` with defaults. Override via:
1. `terraform.tfvars` files in environment directories
2. `-var-file` flag
3. `-var` command line arguments

### Critical Variables to Review

**EKS deployment:**
- `environment`: Deployment environment (test/prod)
- `aws_region`: AWS region
- `vpc_cidr`: VPC CIDR block
- `eks_public_access_cidrs`: IP ranges allowed to access EKS API
- `aurora_master_password`: Database password (change for production)

**Temporal deployment:**
- `eks_cluster_name`: Target EKS cluster
- `temporal_namespace`: Namespace prefix
- `environment`: Namespace suffix

## Development Workflow

### Making Infrastructure Changes

1. Read existing configuration files first
2. Understand module dependencies (check `depends_on` blocks)
3. Update variables in appropriate tfvars file
4. Run `tofu plan` to preview changes
5. Review plan output carefully
6. Apply changes with `tofu apply`

### Testing Changes

**For EKS + AWS Load Balancer Controller:**
- Deploy test nginx application with Ingress resource
- Verify ALB creation and target health
- Reference: [aws/eks/Documentation.md](aws/eks/Documentation.md) section "Testing with Nginx ALB"

**For Temporal:**
- Check pod status: `kubectl get pods -n temporal`
- Check services: `kubectl get svc -n temporal`
- Review logs if issues occur

### Module Development

When modifying modules:
- Each module has its own `variables.tf`, `main.tf`, `outputs.tf`
- Modules are reusable across environments
- Use `local` values in root for naming conventions
- Tag all resources with `common_tags`

## Important Notes

### Provider Configuration
- EKS module uses AWS provider with optional profile configuration (currently commented out)
- Temporal module dynamically configures Kubernetes/Helm providers using EKS cluster data sources
- Provider versions must match requirements in `versions.tf`

### Commented Code
- Several sections are commented out (Redis module, Helm add-ons in main EKS deployment)
- Do not remove commented code without understanding why it was disabled
- Ask before uncommenting large sections

### Naming Conventions
Naming follows pattern defined in `locals.tf`:
- EKS cluster: `eks-{client_id}-{environment}-01`
- Resources: `{resource-type}-{client_id}-{environment}`

### Subnet Types and Usage
- **EKS subnets**: Worker nodes, EFS mount targets
- **Gateway subnets**: NAT Gateway, public-facing ALBs
- **SQL subnets**: Aurora/RDS databases
Never use SQL subnets for EKS workloads or vice versa.

### AWS Load Balancer Controller
- Automatically discovers subnets via Kubernetes tags
- Creates ALBs for internet-facing Ingress in Gateway (public) subnets
- Creates internal ALBs for internal Ingress in EKS (private) subnets
- Security groups auto-created and managed by controller

### State Management
- No backend configuration exists in the repository
- State is likely stored locally or configured externally
- Check with team before making state-related changes

## Troubleshooting

### Common Issues

**Pods not starting:**
```bash
kubectl describe pod -n <namespace> <pod-name>
kubectl logs -n <namespace> <pod-name>
kubectl get events -n <namespace> --sort-by='.lastTimestamp'
```

**Helm deployment timeout:**
- Initial deployments can take 10-15 minutes
- Monitor with: `kubectl get pods -n <namespace> -w`
- Re-run apply after pods are ready

**ALB not provisioning:**
- Verify subnet tags are correct
- Check AWS Load Balancer Controller logs
- Ensure Gateway subnets exist for internet-facing ALBs

**Security group issues:**
- Verify required ports are open (443, 9443, 10250 for EKS)
- Check both cluster SG and additional SG rules
- Ensure egress rules allow internet access (443, 80, 53)

**kubectl access issues:**
```bash
aws eks update-kubeconfig --name <cluster-name> --region <region> --profile <profile>
aws sts get-caller-identity --profile <profile>
```

## Documentation References

- EKS detailed deployment: [aws/eks/Documentation.md](aws/eks/Documentation.md)
- Temporal quickstart: [aws/temporal/QUICKSTART.md](aws/temporal/QUICKSTART.md)
- Temporal docs: https://docs.temporal.io/
- OpenTofu docs: https://opentofu.org/docs/
- AWS EKS docs: https://docs.aws.amazon.com/eks/
