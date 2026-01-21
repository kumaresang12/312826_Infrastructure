# Configuration for test environment
environment  = "sb" # Select test or prod
aws_region   = "us-east-1"

# Client Configuration
client_id    = "devops10"
client_name  = "PE"

# Project Configuration
project_name = "riai"

# =============================================================================
# NETWORK CONFIGURATION
# Network infrastructure comes from Phase1 (network.tfvars)
# Download network.tfvars from S3 and place in this folder, then run:
#   tofu plan -var-file="terraform.tfvars" -var-file="network.tfvars"
# =============================================================================

# EKS Configuration
kubernetes_version = "1.34"
ami_type           = "AL2023_x86_64_STANDARD"  # AL2023 required for EKS 1.34+
eks_instance_types = ["r6i.2xlarge"]
eks_desired_size   = 1
eks_max_size       = 2
eks_min_size       = 1

# EKS API endpoint access - Public and Private
eks_endpoint_private_access = true
eks_endpoint_public_access  = true
eks_public_access_cidrs     = ["213.229.177.182/32"]  # Your current IP

# EKS Access Configuration - API and ConfigMap mode
eks_access_config_authentication_mode = "API_AND_CONFIG_MAP"

# EKS Additional Security Group Configuration
eks_create_additional_security_group = true
eks_additional_security_group_name   = null  # Will auto-generate name
eks_additional_security_group_rules = [
  {
    type        = "ingress"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["10.0.0.0/21"]  # VPC CIDR
    description = "HTTPS access from VPC"
  },
  {
    type        = "ingress"
    from_port   = 8443
    to_port     = 8443
    protocol    = "tcp"
    cidr_blocks = ["10.0.0.0/21"]  # VPC CIDR
    description = "EKS API server secondary port"
  }
]

# EKS Node Group Configuration (optional)
eks_node_group_name = "standard-workers"
eks_kubernetes_labels = {
  "nodeclass" = "coe"
}

# EKS Add-ons Configuration (optional)
eks_enable_coredns        = true
eks_enable_kube_proxy     = true
eks_enable_vpc_cni        = true
eks_enable_ebs_csi_driver = true
eks_enable_efs_csi_driver = true

# EKS Add-ons versions (optional - uses latest compatible if not specified)
eks_addons_versions = {
  # "coredns"            = "v1.10.1-eksbuild.1"
  # "kube-proxy"         = "v1.27.1-eksbuild.1"
  # "vpc-cni"            = "v1.12.6-eksbuild.2"
  # "aws-ebs-csi-driver" = "v1.19.0-eksbuild.2"
  # "aws-efs-csi-driver" = "v1.5.8-eksbuild.1"
}

# Aurora PostgreSQL Configuration
aurora_enable                    = true
aurora_engine_version           = "16.6"

# Traditional Instance Configuration (choose one approach)
aurora_instance_class           = "db.t4g.medium"

# Serverless v2 Configuration (alternative to traditional instances)
# aurora_use_serverless_v2 = true
# aurora_serverless_v2_scaling_configuration = {
#   max_capacity = 2.0    # Maximum ACUs (Aurora Capacity Units 0.5 ACU ≈ 1 GB RAM )
#   min_capacity = 0.5    # Minimum ACUs
# }

aurora_database_name            = "postgres"
aurora_master_username          = "admincoe"
aurora_master_password          = "changeme123!"  # Change this in production!

# Aurora backup and maintenance
aurora_backup_retention_period        = 7
aurora_preferred_backup_window        = "03:00-04:00"
aurora_preferred_maintenance_window   = "sun:04:00-sun:05:00"

# Aurora security and snapshot settings
aurora_deletion_protection      = false  # Set to false for test environment
aurora_skip_final_snapshot      = true   # Skip final snapshot for test
aurora_apply_immediately        = true   # Apply changes immediately in test

# Aurora monitoring
aurora_monitoring_interval                     = 60
aurora_performance_insights_enabled           = true
aurora_performance_insights_retention_period  = 7

# EFS Configuration
efs_enable                    = true
efs_performance_mode         = "generalPurpose"
efs_throughput_mode          = "bursting"
efs_encrypted                = true
efs_enable_backup_policy     = true

# EFS lifecycle policy - disabled for now due to configuration issues
efs_lifecycle_policy = null

# ===================================
# Helm Add-ons Configuration
# ===================================

# AWS Load Balancer Controller - Manages ALB/NLB for Kubernetes Ingress
enable_aws_load_balancer_controller       = true
aws_load_balancer_controller_chart_version = "1.7.0"

# ExternalDNS - Automatically manages Route53 DNS records for services/ingress
enable_external_dns                = false # Enable only if using Route53
external_dns_chart_version         = "1.14.3"
external_dns_domain_filters        = []  # Add your domain(s) here, e.g., ["example.com"]
external_dns_source                = ["ingress", "service"]

# cert-manager - Manages TLS certificates (Let's Encrypt)
enable_cert_manager                = true
cert_manager_chart_version         = "v1.14.0"
cert_manager_email                 = ""  # Add your email for Let's Encrypt notifications
cert_manager_enable_route53        = false  # Set to true for DNS-01 challenge with Route53

# Cluster Autoscaler - Auto-scales EKS worker nodes
enable_cluster_autoscaler          = true
cluster_autoscaler_chart_version   = "9.36.0"
cluster_autoscaler_image_tag       = "v1.34.0"  # Should match your Kubernetes version