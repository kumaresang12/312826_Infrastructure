# Configure the AWS Provider
provider "aws" {
  region  = var.aws_region
  #profile = "coe_test"
}

# Configure Helm Provider
provider "helm" {
  kubernetes {
    host                   = module.eks.cluster_endpoint
    cluster_ca_certificate = base64decode(module.eks.cluster_certificate_authority_data)
    
    exec {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      # This requires the AWS CLI to be installed and configured
      #args = ["eks", "get-token", "--cluster-name", local.eks_cluster_name, "--region", var.aws_region, "--profile", "coe_test"]
      args = ["eks", "get-token", "--cluster-name", local.eks_cluster_name, "--region", var.aws_region]
    }
  }
}

# Configure Kubernetes Provider
provider "kubernetes" {
  host                   = module.eks.cluster_endpoint
  cluster_ca_certificate = base64decode(module.eks.cluster_certificate_authority_data)
  
  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    # This requires the AWS CLI to be installed and configured
    #args = ["eks", "get-token", "--cluster-name", local.eks_cluster_name, "--region", var.aws_region, "--profile", "coe_test"]
    args = ["eks", "get-token", "--cluster-name", local.eks_cluster_name, "--region", var.aws_region]
  }
}

# =============================================================================
# Application Infrastructure Modules
# Network infrastructure (VPC, Subnets, NAT Gateway) is provided by Phase1
# These modules use the subnet IDs from Phase1's network.tfvars
# =============================================================================

# EKS Module
module "eks" {
  source = "./modules/eks"

  cluster_name       = local.eks_cluster_name
  kubernetes_version = var.kubernetes_version
  
  # Use EKS subnets (resolved from SSM or variables)
  subnet_ids = local.resolved_eks_subnet_ids
  
  # Use EKS subnets for worker nodes
  node_subnet_ids = local.resolved_eks_subnet_ids

  # Access configuration
  endpoint_private_access           = var.eks_endpoint_private_access
  endpoint_public_access            = var.eks_endpoint_public_access
  public_access_cidrs               = var.eks_public_access_cidrs
  access_config_authentication_mode = var.eks_access_config_authentication_mode

  # Security Group configuration
  vpc_id                              = local.resolved_vpc_id
  vpc_cidr                            = local.resolved_vpc_cidr
  vpn_cidr                            = var.vpn_cidr
  create_additional_security_group    = var.eks_create_additional_security_group
  additional_security_group_name      = var.eks_additional_security_group_name
  additional_security_group_rules     = var.eks_additional_security_group_rules

  # Node group configuration
  node_group_name     = var.eks_node_group_name
  kubernetes_labels   = var.eks_kubernetes_labels
  capacity_type       = var.eks_capacity_type
  instance_types      = var.eks_instance_types
  ami_type            = var.ami_type
  desired_size        = var.eks_desired_size
  max_size            = var.eks_max_size
  min_size            = var.eks_min_size
  disk_size           = var.eks_disk_size

  # EKS Add-ons configuration
  enable_coredns         = var.eks_enable_coredns
  enable_kube_proxy      = var.eks_enable_kube_proxy
  enable_vpc_cni         = var.eks_enable_vpc_cni
  enable_ebs_csi_driver  = var.eks_enable_ebs_csi_driver
  enable_efs_csi_driver  = var.eks_enable_efs_csi_driver
  addons_versions        = var.eks_addons_versions

  tags = local.common_tags
}

# EFS Module
module "efs" {
  count  = var.efs_enable ? 1 : 0
  source = "./modules/efs"

  # Naming configuration
  efs_name = local.efs_name

  # Network configuration
  vpc_id = local.resolved_vpc_id
  
  # Use EKS subnets for EFS mount targets (where the workloads will run)
  subnet_ids = local.resolved_eks_subnet_ids

  # EFS configuration
  performance_mode                 = var.efs_performance_mode
  throughput_mode                  = var.efs_throughput_mode
  provisioned_throughput_in_mibps  = var.efs_provisioned_throughput_in_mibps
  encrypted                        = var.efs_encrypted
  
  # Security configuration - allow access from VPC CIDR
  create_security_group = true
  allowed_cidr_blocks   = [local.resolved_vpc_cidr]

  # Backup and lifecycle configuration
  enable_backup_policy = var.efs_enable_backup_policy
  lifecycle_policy     = var.efs_lifecycle_policy

  tags = local.common_tags
}

# Application Load Balancer Module
module "alb" {
  count  = var.alb_enable ? 1 : 0
  source = "./modules/alb"

  # Naming configuration
  name = local.alb_name

  # Network configuration
  vpc_id     = local.resolved_vpc_id
  subnet_ids = local.resolved_gateway_subnet_ids


  # ALB configuration
  internal                   = var.alb_internal
  enable_deletion_protection = var.alb_enable_deletion_protection

  # Security configuration
  create_security_group         = var.alb_create_security_group
  ingress_cidr_blocks           = var.alb_ingress_cidr_blocks
  security_group_ids            = [module.eks.cluster_security_group_id]

  # SSL/TLS configuration
  certificate_arn = var.alb_certificate_arn
  ssl_policy      = var.alb_ssl_policy

  # Access logs configuration
  enable_access_logs = var.alb_enable_access_logs
  access_logs_bucket = var.alb_access_logs_bucket
  access_logs_prefix = var.alb_access_logs_prefix

  tags = local.common_tags

  depends_on = [
    module.eks
  ]
}

# Helm Add-ons Module
module "helm_addons" {
  source = "./modules/helm_addons"

  # Cluster information
  cluster_name                        = local.eks_cluster_name
  cluster_endpoint                    = module.eks.cluster_endpoint
  cluster_certificate_authority_data  = module.eks.cluster_certificate_authority_data
  oidc_provider_arn                   = module.eks.oidc_provider_arn
  oidc_provider_url                   = module.eks.oidc_provider_url
  vpc_id                              = local.resolved_vpc_id
  aws_region                          = var.aws_region

  # AWS Load Balancer Controller
  enable_aws_load_balancer_controller       = var.enable_aws_load_balancer_controller
  aws_load_balancer_controller_chart_version = var.aws_load_balancer_controller_chart_version

  # ExternalDNS
  enable_external_dns           = var.enable_external_dns
  external_dns_chart_version    = var.external_dns_chart_version
  external_dns_domain_filters   = var.external_dns_domain_filters
  external_dns_source           = var.external_dns_source

  # cert-manager
  enable_cert_manager           = var.enable_cert_manager
  cert_manager_chart_version    = var.cert_manager_chart_version
  cert_manager_email            = var.cert_manager_email
  cert_manager_enable_route53   = var.cert_manager_enable_route53

  # Cluster Autoscaler
  enable_cluster_autoscaler         = var.enable_cluster_autoscaler
  cluster_autoscaler_chart_version  = var.cluster_autoscaler_chart_version
  cluster_autoscaler_image_tag      = var.cluster_autoscaler_image_tag

  tags = local.common_tags

  depends_on = [
    module.eks,
    module.eks.access_entry_created
  ]
}

# =============================================================================
# GitHub Actions OIDC IAM Role
# =============================================================================
# Creates an IAM role for GitHub Actions to assume via OIDC federation.
# This enables secure, credential-less authentication for CI/CD workflows.
# The role ARN can be derived using: arn:aws:iam::${ACCOUNT_ID}:role/${role_name}
# =============================================================================

module "github_oidc" {
  count  = var.enable_github_oidc && var.github_org != "" && var.github_repo != "" ? 1 : 0
  source = "./modules/github-oidc"

  # Role naming follows pattern: github-actions-${environment}-deploy
  role_name   = local.github_actions_role_name
  github_org  = var.github_org
  github_repo = var.github_repo

  # Environment and branch restrictions
  allowed_branches     = var.github_oidc_allowed_branches
  allowed_environments = local.github_oidc_environments

  # OIDC provider configuration
  create_oidc_provider = var.github_oidc_create_provider
  oidc_provider_arn    = var.github_oidc_provider_arn
  max_session_duration = var.github_oidc_max_session_duration

  # Terraform state access permissions
  enable_terraform_state_access  = true
  terraform_state_bucket         = var.terraform_state_bucket
  terraform_state_dynamodb_table = var.terraform_state_dynamodb_table

  # EKS and SSM access (required for deployments)
  enable_eks_access    = true
  enable_ssm_access    = true
  ssm_parameter_prefix = "/${var.environment_name}/riai"

  # Optional permissions
  enable_ecr_access = var.github_oidc_enable_ecr_access
  enable_s3_access  = var.github_oidc_enable_s3_access
  s3_bucket_arns    = var.github_oidc_s3_bucket_arns

  tags = local.common_tags
}
