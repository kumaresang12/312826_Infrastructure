# AWS Provider Configuration
variable "aws_region" {
  description = "AWS region for resources"
  type        = string
  default     = "us-east-1"
}

# Environment Configuration
variable "environment" {
  description = "Environment name (dev, staging, prod)"
  type        = string
  default     = "dev"
}

# Client Configuration
variable "client_id" {
  description = "Client identifier (e.g., cl5, cl6, cl7)"
  type        = string
  default     = "cl5"
}

variable "client_name" {
  description = "Client name for resource naming"
  type        = string
  default     = "client5"
}

# =============================================================================
# Phase1 Network Infrastructure Outputs (from network.tfvars)
# These values are required and come from Phase1 deployment
# =============================================================================

# VPC Configuration
variable "vpc_id" {
  description = "VPC ID from Phase1"
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR block of the VPC from Phase1"
  type        = string
}

# Public Subnets (Gateway subnets)
variable "public_subnet_01_id" {
  description = "Public subnet 01 ID from Phase1 (Gateway AZ1)"
  type        = string
}

variable "public_subnet_02_id" {
  description = "Public subnet 02 ID from Phase1 (Gateway AZ2)"
  type        = string
}

variable "public_subnet_ids" {
  description = "List of public subnet IDs from Phase1"
  type        = list(string)
  default     = []
}

# Private Subnets (EKS + SQL subnets)
variable "private_subnet_01_id" {
  description = "Private subnet 01 ID from Phase1 (EKS AZ1)"
  type        = string
}

variable "private_subnet_02_id" {
  description = "Private subnet 02 ID from Phase1 (EKS AZ2)"
  type        = string
}

variable "private_subnet_03_id" {
  description = "Private subnet 03 ID from Phase1 (SQL AZ1)"
  type        = string
}

variable "private_subnet_04_id" {
  description = "Private subnet 04 ID from Phase1 (SQL AZ2)"
  type        = string
}

variable "private_subnet_ids" {
  description = "List of private subnet IDs from Phase1"
  type        = list(string)
  default     = []
}

# Route Tables from Phase1
variable "public_route_table_id" {
  description = "Public route table ID from Phase1"
  type        = string
  default     = ""
}

variable "private_route_table_01_id" {
  description = "Private route table 01 ID from Phase1"
  type        = string
  default     = ""
}

variable "private_route_table_02_id" {
  description = "Private route table 02 ID from Phase1"
  type        = string
  default     = ""
}

variable "private_route_table_ids" {
  description = "List of private route table IDs from Phase1"
  type        = list(string)
  default     = []
}

# =============================================================================
# End of Phase1 Network Infrastructure Variables
# =============================================================================

# Resource Naming Variables
variable "project_name" {
  description = "Name of the project for resource naming"
  type        = string
  default     = "ALIP-PaaS"
}

# EKS Configuration
variable "kubernetes_version" {
  description = "Kubernetes version for the EKS cluster"
  type        = string
  default     = "1.27"
}

variable "eks_endpoint_private_access" {
  description = "Whether the Amazon EKS private API server endpoint is enabled"
  type        = bool
  default     = true
}

variable "eks_endpoint_public_access" {
  description = "Whether the Amazon EKS public API server endpoint is enabled"
  type        = bool
  default     = true
}

variable "eks_public_access_cidrs" {
  description = "List of CIDR blocks that can access the Amazon EKS public API server endpoint"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "eks_access_config_authentication_mode" {
  description = "The authentication mode for the cluster. Valid values are CONFIG_MAP, API or API_AND_CONFIG_MAP"
  type        = string
  default     = "API_AND_CONFIG_MAP"
}

variable "eks_create_additional_security_group" {
  description = "Whether to create an additional security group for the EKS cluster"
  type        = bool
  default     = true
}

variable "eks_additional_security_group_name" {
  description = "Name for the additional security group"
  type        = string
  default     = null
}

variable "eks_additional_security_group_rules" {
  description = "List of security group rules for the additional security group"
  type = list(object({
    type        = string
    from_port   = number
    to_port     = number
    protocol    = string
    cidr_blocks = list(string)
    description = string
  }))
  default = [
    {
      type        = "ingress"
      from_port   = 443
      to_port     = 443
      protocol    = "tcp"
      cidr_blocks = ["10.0.0.0/8"]
      description = "HTTPS access from private networks"
    }
  ]
}

variable "eks_capacity_type" {
  description = "Type of capacity associated with the EKS Node Group. Valid values: ON_DEMAND, SPOT"
  type        = string
  default     = "ON_DEMAND"
}

variable "eks_instance_types" {
  description = "List of instance types associated with the EKS Node Group"
  type        = list(string)
  default     = ["t3.medium"]
}

variable "ami_type" {
  description = "Type of Amazon Machine Image (AMI) associated with the EKS Node Group. Use AL2023_x86_64_STANDARD for EKS 1.34+"
  type        = string
  default     = "AL2023_x86_64_STANDARD"
}

variable "eks_desired_size" {
  description = "Desired number of nodes in the EKS Node Group"
  type        = number
  default     = 2
}

variable "eks_max_size" {
  description = "Maximum number of nodes in the EKS Node Group"
  type        = number
  default     = 4
}

variable "eks_min_size" {
  description = "Minimum number of nodes in the EKS Node Group"
  type        = number
  default     = 1
}

variable "eks_disk_size" {
  description = "Disk size in GiB for worker nodes"
  type        = number
  default     = 20
}

variable "eks_node_group_name" {
  description = "Name for the EKS node group"
  type        = string
  default     = null
}

variable "eks_kubernetes_labels" {
  description = "Key-value mapping of Kubernetes labels to assign to the nodes"
  type        = map(string)
  default     = {}
}

# EKS Add-ons Configuration
variable "eks_enable_coredns" {
  description = "Enable CoreDNS add-on"
  type        = bool
  default     = true
}

variable "eks_enable_kube_proxy" {
  description = "Enable kube-proxy add-on"
  type        = bool
  default     = true
}

variable "eks_enable_vpc_cni" {
  description = "Enable Amazon VPC CNI add-on"
  type        = bool
  default     = true
}

variable "eks_enable_ebs_csi_driver" {
  description = "Enable Amazon EBS CSI Driver add-on"
  type        = bool
  default     = true
}

variable "eks_enable_efs_csi_driver" {
  description = "Enable Amazon EFS CSI Driver add-on"
  type        = bool
  default     = false
}

variable "eks_addons_versions" {
  description = "Map of EKS add-on versions. If not specified, uses latest compatible version"
  type        = map(string)
  default     = {}
}

# Aurora PostgreSQL Configuration
variable "aurora_enable" {
  description = "Enable Aurora PostgreSQL cluster"
  type        = bool
  default     = false
}

variable "aurora_engine_version" {
  description = "Aurora PostgreSQL engine version"
  type        = string
  default     = "15.4"
}

variable "aurora_instance_class" {
  description = "Instance class for Aurora instances"
  type        = string
  default     = "db.r6g.large"
}

variable "aurora_database_name" {
  description = "Name of the database to create"
  type        = string
  default     = "postgres"
}

variable "aurora_master_username" {
  description = "Master username for the database"
  type        = string
  default     = "postgres"
}

variable "aurora_master_password" {
  description = "Master password for the database"
  type        = string
  sensitive   = true
  default     = null
}

variable "aurora_backup_retention_period" {
  description = "Days to retain backups"
  type        = number
  default     = 7
}

variable "aurora_preferred_backup_window" {
  description = "Preferred backup window"
  type        = string
  default     = "03:00-04:00"
}

variable "aurora_preferred_maintenance_window" {
  description = "Preferred maintenance window"
  type        = string
  default     = "sun:04:00-sun:05:00"
}

variable "aurora_deletion_protection" {
  description = "Enable deletion protection"
  type        = bool
  default     = true
}

variable "aurora_skip_final_snapshot" {
  description = "Whether to skip final snapshot"
  type        = bool
  default     = false
}

variable "aurora_apply_immediately" {
  description = "Apply changes immediately"
  type        = bool
  default     = false
}

variable "aurora_monitoring_interval" {
  description = "Enhanced monitoring interval in seconds"
  type        = number
  default     = 60
}

variable "aurora_performance_insights_enabled" {
  description = "Enable Performance Insights"
  type        = bool
  default     = true
}

variable "aurora_performance_insights_retention_period" {
  description = "Performance Insights retention period in days"
  type        = number
  default     = 7
}

variable "aurora_use_serverless_v2" {
  description = "Use Aurora Serverless v2 scaling instead of traditional instances"
  type        = bool
  default     = false
}

variable "aurora_serverless_v2_scaling_configuration" {
  description = "Aurora Serverless v2 scaling configuration"
  type = object({
    max_capacity = number
    min_capacity = number
  })
  default = {
    max_capacity = 1
    min_capacity = 0.5
  }
}

# EFS Configuration
variable "efs_enable" {
  description = "Enable EFS filesystem"
  type        = bool
  default     = false
}

variable "efs_performance_mode" {
  description = "The file system performance mode. Can be either generalPurpose or maxIO"
  type        = string
  default     = "generalPurpose"
}

variable "efs_throughput_mode" {
  description = "Throughput mode for the file system. Valid values: bursting, provisioned, or elastic"
  type        = string
  default     = "bursting"
}

variable "efs_provisioned_throughput_in_mibps" {
  description = "The throughput, measured in MiB/s, that you want to provision for the file system"
  type        = number
  default     = null
}

variable "efs_encrypted" {
  description = "If true, the EFS will be encrypted"
  type        = bool
  default     = true
}

variable "efs_enable_backup_policy" {
  description = "Enable automatic backups for EFS"
  type        = bool
  default     = true
}

variable "efs_lifecycle_policy" {
  description = "EFS lifecycle policy configuration"
  type = object({
    transition_to_ia                    = optional(string, "AFTER_30_DAYS")
    transition_to_primary_storage_class = optional(string, "AFTER_1_ACCESS")
  })
  default = {
    transition_to_ia                    = "AFTER_30_DAYS"
    transition_to_primary_storage_class = "AFTER_1_ACCESS"
  }
}

# ===================================
# Helm Add-ons Variables
# ===================================

# AWS Load Balancer Controller
variable "enable_aws_load_balancer_controller" {
  description = "Enable AWS Load Balancer Controller"
  type        = bool
  default     = false
}

variable "aws_load_balancer_controller_chart_version" {
  description = "Version of the AWS Load Balancer Controller Helm chart"
  type        = string
  default     = "1.7.0"
}

# ExternalDNS
variable "enable_external_dns" {
  description = "Enable ExternalDNS"
  type        = bool
  default     = false
}

variable "external_dns_chart_version" {
  description = "Version of the ExternalDNS Helm chart"
  type        = string
  default     = "1.14.3"
}

variable "external_dns_domain_filters" {
  description = "List of domains to manage with ExternalDNS"
  type        = list(string)
  default     = []
}

variable "external_dns_source" {
  description = "Sources to monitor for DNS records (ingress, service, etc.)"
  type        = list(string)
  default     = ["ingress", "service"]
}

# cert-manager
variable "enable_cert_manager" {
  description = "Enable cert-manager"
  type        = bool
  default     = false
}

variable "cert_manager_chart_version" {
  description = "Version of the cert-manager Helm chart"
  type        = string
  default     = "v1.14.0"
}

variable "cert_manager_email" {
  description = "Email address for Let's Encrypt notifications"
  type        = string
  default     = ""
}

variable "cert_manager_enable_route53" {
  description = "Enable Route53 DNS-01 challenge for cert-manager"
  type        = bool
  default     = false
}

# Cluster Autoscaler
variable "enable_cluster_autoscaler" {
  description = "Enable Cluster Autoscaler"
  type        = bool
  default     = false
}

variable "cluster_autoscaler_chart_version" {
  description = "Version of the Cluster Autoscaler Helm chart"
  type        = string
  default     = "9.36.0"
}

variable "cluster_autoscaler_image_tag" {
  description = "Image tag for Cluster Autoscaler (should match Kubernetes version)"
  type        = string
  default     = ""
}