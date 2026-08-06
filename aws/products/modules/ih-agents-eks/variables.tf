# =============================================================================
# Environment
# =============================================================================

variable "environment_name" {
  description = "Environment name used for SSM paths and resource naming (e.g., devops03)"
  type        = string
}

variable "client_id" {
  description = "Client identifier used in resource naming (e.g., riai)"
  type        = string
}

variable "tags" {
  description = "Tags to apply to all resources (passed from root common_tags)"
  type        = map(string)
  default     = {}
}

# =============================================================================
# Network
# =============================================================================

variable "vpn_cidr" {
  description = "VPN CIDR block for EKS control plane security group rules"
  type        = string
  default     = "172.16.0.0/21"
}

# =============================================================================
# EKS Cluster
# =============================================================================

variable "kubernetes_version" {
  description = "Kubernetes version for the EKS cluster"
  type        = string
  default     = "1.34"
}

variable "instance_types" {
  description = "EC2 instance types for the EKS node group"
  type        = list(string)
  default     = ["r6i.xlarge"]
}

variable "ami_type" {
  description = "AMI type for EKS node group"
  type        = string
  default     = "AL2023_x86_64_STANDARD"
}

variable "capacity_type" {
  description = "Capacity type for the EKS node group (ON_DEMAND or SPOT)"
  type        = string
  default     = "ON_DEMAND"
}

variable "desired_size" {
  description = "Desired number of EKS nodes"
  type        = number
  default     = 2
}

variable "max_size" {
  description = "Maximum number of EKS nodes"
  type        = number
  default     = 4
}

variable "min_size" {
  description = "Minimum number of EKS nodes"
  type        = number
  default     = 2
}

variable "disk_size" {
  description = "Disk size in GiB for EKS worker nodes"
  type        = number
  default     = 50
}

variable "enable_cloudwatch_observability" {
  description = "Enable CloudWatch Observability add-on (deploys CloudWatch Agent DaemonSet)"
  type        = bool
  default     = true
}

variable "addons_versions" {
  description = "Pinned versions for EKS add-ons. Always pin — latest can break pods."
  type        = map(string)
  default = {
    "amazon-cloudwatch-observability" = "v4.10.3-eksbuild.1"
    "coredns"                         = "v1.12.3-eksbuild.1"
    "kube-proxy"                      = "v1.34.0-eksbuild.2"
    "vpc-cni"                         = "v1.20.4-eksbuild.2"
    "aws-ebs-csi-driver"              = "v1.56.0-eksbuild.1"
  }
}

# =============================================================================
# ALB
# =============================================================================

variable "alb_enable_deletion_protection" {
  description = "Enable deletion protection on the internal ALB"
  type        = bool
  default     = false
}

variable "alb_enable_access_logs" {
  description = "Enable access logging on the internal ALB"
  type        = bool
  default     = false
}

variable "alb_access_logs_bucket" {
  description = "S3 bucket name for ALB access logs (required when alb_enable_access_logs is true)"
  type        = string
  default     = ""
}

variable "alb_access_logs_prefix" {
  description = "S3 key prefix for ALB access logs (defaults to ih-agents-eks/<environment_name>)"
  type        = string
  default     = ""
}
