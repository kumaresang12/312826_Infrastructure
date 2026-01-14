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
      args = ["eks", "get-token", "--cluster-name", local.eks_cluster_name, "--region", var.aws_region, "--profile", "coe_test"]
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
    args = ["eks", "get-token", "--cluster-name", local.eks_cluster_name, "--region", var.aws_region, "--profile", "coe_test"]
  }
}


# VPC Module
module "vpc" {
  source = "./modules/vpc"

  vpc_cidr             = var.vpc_cidr
  vpc_name             = local.vpc_name
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = local.common_tags
}


# Subnets Module
module "subnets" {
  source = "./modules/subnets"

  vpc_id           = module.vpc.vpc_id
  subnets          = var.subnets
  subnet_names     = local.subnet_names
  eks_cluster_name = local.eks_cluster_name

  common_tags = local.common_tags
}

# Networking Module
module "networking" {
  source = "./modules/networking"

  vpc_id                    = module.vpc.vpc_id
  igw_name                  = local.internet_gateway_name
  enable_nat_gateway        = true
  nat_gateway_name          = local.nat_gateway_name
  # Use first Gateway subnet for NAT Gateway
  nat_gateway_subnet_id     = module.subnets.subnet_ids[keys({ for k, v in var.subnets : k => v if v.type == "Gateway" })[0]]
  private_route_table_name  = local.private_route_table_name
  
  # Associate all EKS and SQL subnets with private routing (they need NAT Gateway for internet access)
  private_subnet_ids = [
    for k, v in var.subnets : module.subnets.subnet_ids[k] if v.type == "EKS" || v.type == "SQL"
  ]

  # Enable public route table for Gateway subnets (direct internet access)
  create_public_route_table = true
  public_route_table_name   = local.public_route_table_name
  public_subnet_ids = [
    for k, v in var.subnets : module.subnets.subnet_ids[k] if v.type == "Gateway"
  ]

  tags = local.common_tags
}

# VPC Endpoints for private EKS cluster connectivity
module "vpc_endpoints" {
  source = "./modules/vpc_endpoints"

  vpc_id          = module.vpc.vpc_id
  vpc_cidr        = var.vpc_cidr
  subnet_ids      = [for k, v in var.subnets : module.subnets.subnet_ids[k] if v.type == "EKS"]
  route_table_ids = [module.networking.private_route_table_id]

  # Enable required endpoints for EKS
  enable_eks_endpoint     = true
  enable_ec2_endpoint     = true
  enable_ecr_dkr_endpoint = true
  enable_ecr_api_endpoint = true
  enable_s3_endpoint      = true
  enable_logs_endpoint    = true
  enable_sts_endpoint     = true

  tags = local.common_tags

  depends_on = [
    module.vpc,
    module.subnets,
    module.networking
  ]
}

# EKS Module
module "eks" {
  source = "./modules/eks"

  cluster_name       = local.eks_cluster_name
  kubernetes_version = var.kubernetes_version
  
  # Use only EKS subnets for cluster control plane (for ENI placement)
  subnet_ids = [
    for k, v in var.subnets : module.subnets.subnet_ids[k] if v.type == "EKS"
  ]
  
  # Use only EKS subnets for worker nodes
  node_subnet_ids = [
    for k, v in var.subnets : module.subnets.subnet_ids[k] if v.type == "EKS"
  ]

  # Access configuration
  endpoint_private_access           = var.eks_endpoint_private_access
  endpoint_public_access            = var.eks_endpoint_public_access
  public_access_cidrs               = var.eks_public_access_cidrs
  access_config_authentication_mode = var.eks_access_config_authentication_mode

  # Security Group configuration
  vpc_id                              = module.vpc.vpc_id
  vpc_cidr                            = var.vpc_cidr
  create_additional_security_group    = var.eks_create_additional_security_group
  additional_security_group_name      = var.eks_additional_security_group_name
  additional_security_group_rules     = var.eks_additional_security_group_rules

  #fpe
  ami_type = "AL2023_x86_64_STANDARD"

  # Node group configuration
  node_group_name     = var.eks_node_group_name
  kubernetes_labels   = var.eks_kubernetes_labels
  capacity_type       = var.eks_capacity_type
  instance_types      = var.eks_instance_types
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

  depends_on = [
    module.vpc,
    module.subnets,
    module.networking,
    module.vpc_endpoints
  ]
}

# Aurora PostgreSQL Module
module "aurora" {
  count  = var.aurora_enable ? 1 : 0
  source = "./modules/aurora"

  # Naming configuration
  cluster_identifier    = local.aurora_cluster_name
  instance_identifier   = local.aurora_instance_name
  db_subnet_group_name  = local.aurora_db_subnet_group_name

  # Engine configuration
  engine_version        = var.aurora_engine_version
  instance_class        = var.aurora_instance_class
  
  # Serverless v2 configuration
  use_serverless_v2                    = var.aurora_use_serverless_v2
  serverless_v2_scaling_configuration  = var.aurora_serverless_v2_scaling_configuration

  # Database configuration
  database_name         = var.aurora_database_name
  master_username       = var.aurora_master_username
  master_password       = var.aurora_master_password

  # Network configuration - Use SQL subnets for Aurora
  subnet_ids = [
    for k, v in var.subnets : module.subnets.subnet_ids[k] if v.type == "SQL"
  ]

  # Backup and maintenance configuration
  backup_retention_period        = var.aurora_backup_retention_period
  preferred_backup_window        = var.aurora_preferred_backup_window
  preferred_maintenance_window   = var.aurora_preferred_maintenance_window

  # Snapshot configuration
  skip_final_snapshot           = var.aurora_skip_final_snapshot
  final_snapshot_identifier     = var.aurora_skip_final_snapshot ? null : local.aurora_final_snapshot_id
  deletion_protection           = var.aurora_deletion_protection
  apply_immediately             = var.aurora_apply_immediately

  # Monitoring configuration
  monitoring_interval                        = var.aurora_monitoring_interval
  performance_insights_enabled              = var.aurora_performance_insights_enabled
  performance_insights_retention_period     = var.aurora_performance_insights_retention_period

  tags = local.common_tags

  depends_on = [
    module.vpc,
    module.subnets,
    module.networking
  ]
}

# EFS Module
module "efs" {
  count  = var.efs_enable ? 1 : 0
  source = "./modules/efs"

  # Naming configuration
  efs_name = local.efs_name

  # Network configuration
  vpc_id = module.vpc.vpc_id
  
  # Use EKS subnets for EFS mount targets (where the workloads will run)
  subnet_ids = [
    for k, v in var.subnets : module.subnets.subnet_ids[k] if v.type == "EKS"
  ]

  # EFS configuration
  performance_mode                 = var.efs_performance_mode
  throughput_mode                  = var.efs_throughput_mode
  provisioned_throughput_in_mibps  = var.efs_provisioned_throughput_in_mibps
  encrypted                        = var.efs_encrypted
  
  # Security configuration - allow access from VPC CIDR
  create_security_group = true
  allowed_cidr_blocks   = [var.vpc_cidr]

  # Backup and lifecycle configuration
  enable_backup_policy = var.efs_enable_backup_policy
  lifecycle_policy     = var.efs_lifecycle_policy

  tags = local.common_tags

  depends_on = [
    module.vpc,
    module.subnets,
    module.networking
  ]
}

# Application Load Balancer Module
module "alb" {
  count  = var.alb_enable ? 1 : 0
  source = "./modules/alb"

  # Naming configuration
  name = local.alb_name

  # Network configuration
  vpc_id     = module.vpc.vpc_id
  subnet_ids = [
    for k, v in var.subnets : module.subnets.subnet_ids[k] if v.type == "Gateway"
  ]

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
    module.vpc,
    module.subnets,
    module.networking
  ]
}


# Redis Module
module "redis" {
  count  = var.redis_enable ? 1 : 0
  source = "./modules/redis"

  # Naming configuration
  redis_name = var.redis_name

  # Instance configuration
  redis_instance_type       = var.redis_instance_type
  redis_version            = var.redis_version
  redis_num_cache_clusters = var.redis_num_cache_clusters
  redis_num_node_groups    = var.redis_num_node_groups

  # Network configuration
  vpc_id = module.vpc.vpc_id
  
  # Use EKS subnets for Redis (where the workloads will run)
  subnet_ids = [
    for k, v in var.subnets : module.subnets.subnet_ids[k] if v.type == "EKS"
  ]

  # Security configuration - allow access from EKS security group and VPC CIDR
  allowed_security_group_ids = [module.eks.cluster_security_group_id]
  allowed_cidr_blocks        = [var.vpc_cidr]

  # Security and encryption
  at_rest_encryption_enabled  = var.redis_at_rest_encryption_enabled
  transit_encryption_enabled  = var.redis_transit_encryption_enabled
  auth_token                  = var.redis_auth_token

  # Maintenance and backup configuration
  auto_minor_version_upgrade = var.redis_auto_minor_version_upgrade
  maintenance_window        = var.redis_maintenance_window
  snapshot_retention_limit  = var.redis_snapshot_retention_limit
  snapshot_window          = var.redis_snapshot_window

  tags = local.common_tags

  depends_on = [
    module.vpc,
    module.subnets,
    module.networking
  ]
}
/*

# Helm Add-ons Module
module "helm_addons" {
  source = "./modules/helm_addons"

  # Cluster information
  cluster_name                        = local.eks_cluster_name
  cluster_endpoint                    = module.eks.cluster_endpoint
  cluster_certificate_authority_data  = module.eks.cluster_certificate_authority_data
  oidc_provider_arn                   = module.eks.oidc_provider_arn
  oidc_provider_url                   = module.eks.oidc_provider_url
  vpc_id                              = module.vpc.vpc_id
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
*/