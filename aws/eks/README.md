# AWS CoE Infrastructure as Code with OpenTofu

This project deploys a comprehensive AWS infrastructure using OpenTofu (Terraform-compatible) with a modular architecture. The infrastructure is designed to support CoE application with Amazon EKS, Aurora PostgreSQL, and EFS storage in a secure, multi-subnet VPC environment.

## Architecture Overview

The infrastructure consists of the following components:

### Core Infrastructure
- **VPC**: Isolated virtual private cloud with DNS resolution enabled
- **Subnets**: Multi-AZ subnet architecture with dedicated subnets for different workloads:
  - **EKS Subnets**: Private subnets for Kubernetes worker nodes
  - **SQL Subnets**: Private subnets for database instances
  - **Gateway Subnets**: Public subnets for load balancers and NAT gateways
- **Networking**: Internet Gateway, NAT Gateway, and route tables for proper traffic routing
- **VPC Endpoints**: Private endpoints for AWS services (EKS, ECR, S3, CloudWatch, etc.)

### Container Platform
- **Amazon EKS**: Managed Kubernetes cluster with:
  - Private control plane endpoints
  - Managed node groups with auto-scaling
  - Essential add-ons (CoreDNS, kube-proxy, VPC CNI, EBS CSI, EFS CSI)
  - Custom security groups and access controls

### Database Services
- **Aurora PostgreSQL**: Serverless v2 compatible cluster with:
  - Multi-AZ deployment for high availability
  - Automated backups and maintenance windows
  - Performance Insights and monitoring
  - Optional deletion protection

### Storage Services
- **Amazon EFS**: Elastic File System for persistent storage with:
  - Mount targets across multiple AZs
  - Encryption at rest and in transit
  - Lifecycle policies for cost optimization
  - Backup policies for data protection

### Caching Services (DISABLED)
- **Amazon ElastiCache for Redis**: In-memory caching solution with:
  - Multi-AZ deployment for high availability
  - Cluster mode disabled for simplified management
  - Configurable node count and instance types
  - Encryption at rest and in transit
  - Automated backups and maintenance windows
  - Dedicated security group for network isolation

## Project Structure

```
├── main.tf                 # Main configuration file
├── variables.tf            # Variable definitions
├── locals.tf              # Local values and computed names
├── outputs.tf             # Output definitions
├── versions.tf            # Provider version constraints
├── environments/          # Environment-specific configurations
│   └── coe_test/
│       ├── prod/
│       │   └── terraform.tfvars
│       └── test/
│           └── terraform.tfvars
└── modules/               # Reusable Terraform modules
    ├── aurora/            # Aurora PostgreSQL cluster
    ├── efs/               # Elastic File System
    ├── eks/               # Elastic Kubernetes Service
    ├── networking/        # Internet/NAT gateways and routing
    ├── redis/             # ElastiCache Redis cluster
    ├── subnets/           # Subnet creation and management
    ├── vpc/               # Virtual Private Cloud
    └── vpc_endpoints/     # VPC endpoints for AWS services
```

## Prerequisites

### Software Requirements
- [OpenTofu](https://opentofu.org/) >= 1.0
- [AWS CLI](https://aws.amazon.com/cli/) configured with appropriate credentials
- Access to an AWS account with sufficient permissions

### AWS Permissions
The deployment requires the following AWS service permissions:
- EC2 (VPC, Subnets, Security Groups, Internet Gateway, NAT Gateway)
- EKS (Cluster, Node Groups, Add-ons)
- RDS (Aurora clusters and instances)
- EFS (File systems and mount targets)
- ElastiCache (Redis clusters, subnet groups, parameter groups)
- IAM (Roles and policies for EKS)
- CloudWatch (Logs and monitoring)

### AWS Profile Configuration
Ensure your AWS CLI is configured with a profile named `coe_test` or update the provider configuration in `main.tf`:

```bash
aws configure --profile coe_test
```

## Deployment Instructions

### 1. Choose Your Environment
Navigate to the appropriate environment directory:

**For Test Environment:**
```bash
cd environments/coe_test/test
```

**For Production Environment:**
```bash
cd environments/coe_test/prod
```

### 2. Review and Customize Configuration
Edit the `terraform.tfvars` file to match your requirements:

```hcl
# Basic Configuration
environment  = "test"
aws_region   = "us-east-1"
client_id    = "COE"
client_name  = "COE"
project_name = "CoE_Foundation"

# VPC Configuration
vpc_cidr = "10.0.0.0/21"

# Enable/disable optional components
aurora_enable = true
efs_enable    = true
redis_enable  = true
```

### 3. Initialize OpenTofu
```bash
tofu init -reconfigure
```

### 4. Plan the Deployment
Review the planned changes:
```bash
tofu plan -var-file="terraform.tfvars"
```

### 5. Deploy the Infrastructure
Apply the configuration:
```bash
tofu apply -var-file="terraform.tfvars"
```

When prompted, type `yes` to confirm the deployment.

## Configuration Options

### Environment Variables
Key variables that can be customized in `terraform.tfvars`:

| Variable | Description | Default |
|----------|-------------|---------|
| `environment` | Environment name (test/prod) | "test" |
| `aws_region` | AWS deployment region | "us-east-1" |
| `vpc_cidr` | VPC CIDR block | "10.0.0.0/21" |
| `aurora_enable` | Enable Aurora PostgreSQL | false |
| `efs_enable` | Enable EFS storage | false |
| `redis_enable` | Enable Redis ElastiCache | false |
| `kubernetes_version` | EKS cluster version | Latest |

### Redis Configuration
The Redis ElastiCache cluster can be customized with the following variables:

| Variable | Description | Default |
|----------|-------------|---------|
| `redis_name` | Name for the Redis cluster | "" |
| `redis_instance_type` | Instance type for Redis nodes | "cache.m5.large" |
| `redis_version` | Redis version | "6.2.6" |
| `redis_num_cache_clusters` | Number of nodes in the cluster | 3 |
| `redis_num_node_groups` | Number of shards | 1 |
| `redis_at_rest_encryption_enabled` | Enable encryption at rest | true |
| `redis_transit_encryption_enabled` | Enable encryption in transit | true |

### Subnet Configuration
The project uses a flexible subnet configuration system. Each subnet is defined with:
- CIDR block
- Availability Zone
- Type (EKS, SQL, Gateway)
- Public IP mapping preference

### EKS Configuration
The EKS cluster can be customized with:
- Node group sizing and instance types
- Add-ons and their versions
- Access controls and security groups
- Endpoint access configuration

## Accessing the EKS Cluster

After deployment, IAM access entries should be placed first to add Admin groups for Kubernetes to the required.

To configure kubectl access and access after that:

```bash
aws eks update-kubeconfig --region <aws-region> --name <cluster-name> --profile coe_test
kubectl get nodes
```

## Monitoring and Maintenance

### CloudWatch Integration
The infrastructure includes CloudWatch integration for:
- EKS cluster and node metrics
- Aurora performance monitoring
- VPC Flow Logs (if enabled)

### Backup Strategies
- **Aurora**: Automated daily backups with configurable retention
- **EFS**: Optional backup policies for file system protection
- **Redis**: Daily snapshots with configurable retention period
- **EKS**: Cluster configuration is maintained in code

## Cleanup

To destroy the infrastructure:

```bash
cd environments/coe_test/<environment>
tofu destroy -var-file="terraform.tfvars"
```

**Warning**: This will permanently delete all resources. Ensure you have backed up any important data.