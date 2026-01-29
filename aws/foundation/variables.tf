# AWS Provider Configuration
variable "aws_region" {
  description = "AWS region for resources"
  type        = string
  default     = "us-east-1"
}

# =============================================================================
# Environment Configuration (SSM-based)
# =============================================================================

variable "environment_name" {
  description = "Environment name used for SSM parameter paths and resource naming (e.g., devops03, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Environment type (sandbox, development, staging, production)"
  type        = string
  default     = "sandbox"
}

# Client Configuration
variable "client_id" {
  description = "Client identifier (e.g., devops03, pesb01)"
  type        = string
}

variable "product" {
  description = "Product name for resource tagging (e.g., common, tools, connectors)"
  type        = string
  default     = "common"
}

variable "owner" {
  description = "Owner team for resource tagging (e.g., SRE, PE)"
  type        = string
  default     = "SRE"
}

variable "managed_by" {
  description = "Team managing this infrastructure (optional, defaults to 'SRE IAC DevOps')"
  type        = string
  default     = "SRE IAC DevOps"
}

# =============================================================================
# Network Configuration
# NOTE: VPC and subnet information is read from SSM Parameter Store
# populated by the network pipeline. See ssm-inputs.tf
# =============================================================================

variable "vpn_cidr" {
  description = "VPN CIDR block for security group rules (Hub VPN access)"
  type        = string
  default     = ""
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
# ALB Configuration Variables
# ===================================
variable "alb_enable" {
  description = "Enable Application Load Balancer"
  type        = bool
  default     = false
}

variable "alb_internal" {
  description = "Whether the ALB is internal or internet-facing"
  type        = bool
  default     = false
}

variable "alb_enable_deletion_protection" {
  description = "Enable deletion protection for the ALB"
  type        = bool
  default     = false
}

variable "alb_create_security_group" {
  description = "Whether to create a security group for the ALB"
  type        = bool
  default     = true
}

variable "alb_ingress_cidr_blocks" {
  description = "List of CIDR blocks to allow ingress traffic to ALB"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "alb_certificate_arn" {
  description = "ARN of the SSL certificate to use for HTTPS listener"
  type        = string
  default     = ""
}

variable "alb_ssl_policy" {
  description = "SSL policy for HTTPS listener"
  type        = string
  default     = "ELBSecurityPolicy-TLS-1-2-2017-01"
}

variable "alb_enable_access_logs" {
  description = "Enable access logs for the ALB"
  type        = bool
  default     = false
}

variable "alb_access_logs_bucket" {
  description = "S3 bucket name for ALB access logs"
  type        = string
  default     = ""
}

variable "alb_access_logs_prefix" {
  description = "S3 bucket prefix for ALB access logs"
  type        = string
  default     = ""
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

# =============================================================================
# GitHub OIDC IAM Role Configuration
# =============================================================================
# Variables for configuring GitHub Actions OIDC authentication with AWS
# Used by the github-oidc module to create IAM roles for secure CI/CD
# =============================================================================

variable "enable_github_oidc" {
  description = "Enable GitHub OIDC IAM role for GitHub Actions authentication"
  type        = bool
  default     = true
}

variable "github_org" {
  description = "GitHub organization name for OIDC trust policy"
  type        = string
  default     = ""
}

variable "github_repo" {
  description = "GitHub repository name (without org prefix) for OIDC trust policy"
  type        = string
  default     = ""
}

variable "github_oidc_allowed_branches" {
  description = "List of branch names allowed to assume the GitHub Actions role (e.g., ['main', 'develop']). If empty, all branches are allowed."
  type        = list(string)
  default     = []
}

variable "github_oidc_allowed_environments" {
  description = "List of GitHub environment names allowed to assume the role. If empty, defaults to the current environment_name."
  type        = list(string)
  default     = []
}

variable "github_oidc_max_session_duration" {
  description = "Maximum session duration in seconds for the GitHub Actions IAM role (min: 3600, max: 43200)"
  type        = number
  default     = 3600
}

variable "github_oidc_create_provider" {
  description = "Whether to create the GitHub OIDC provider. Set to false if it already exists in the account."
  type        = bool
  default     = true
}

variable "github_oidc_provider_arn" {
  description = "ARN of an existing GitHub OIDC provider. Required if github_oidc_create_provider is false."
  type        = string
  default     = ""
}

variable "terraform_state_bucket" {
  description = "S3 bucket name for Terraform state (used for GitHub OIDC role permissions)"
  type        = string
  default     = "s3-c4a-terraform-remote-state"
}

variable "terraform_state_dynamodb_table" {
  description = "DynamoDB table name for Terraform state locking (optional, for GitHub OIDC role permissions)"
  type        = string
  default     = ""
}

variable "github_oidc_enable_ecr_access" {
  description = "Enable ECR permissions for the GitHub Actions role"
  type        = bool
  default     = true
}

variable "github_oidc_enable_s3_access" {
  description = "Enable S3 bucket access permissions for the GitHub Actions role"
  type        = bool
  default     = false
}

variable "github_oidc_s3_bucket_arns" {
  description = "List of S3 bucket ARNs to grant access to for the GitHub Actions role"
  type        = list(string)
  default     = []
}

# =============================================================================
# Dynamic URL Configuration
# =============================================================================
# These variables enable dynamic URL construction using the pattern:
#   https://{environment_name}.{domain_name}/{service}
# Example: https://devops03.app-coe.com/keycloak
# =============================================================================

variable "domain_name" {
  description = "Base domain name for URL construction (e.g., 'app-coe.com'). URLs are derived as: {environment_name}.{domain_name}/{service}"
  type        = string
  default     = ""
}

variable "enable_https" {
  description = "Whether to use HTTPS for derived URLs. Set to false for development environments without SSL."
  type        = bool
  default     = true
}