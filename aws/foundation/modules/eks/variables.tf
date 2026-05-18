# Cluster Configuration
variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
}

variable "kubernetes_version" {
  description = "Kubernetes version for the EKS cluster"
  type        = string
  default     = "1.27"
}

# Network Configuration
variable "subnet_ids" {
  description = "List of subnet IDs for the EKS cluster"
  type        = list(string)
}

variable "node_subnet_ids" {
  description = "List of subnet IDs for the EKS node group (should be EKS subnets)"
  type        = list(string)
}

# Access Configuration
variable "endpoint_private_access" {
  description = "Whether the Amazon EKS private API server endpoint is enabled"
  type        = bool
  default     = true
}

variable "endpoint_public_access" {
  description = "Whether the Amazon EKS public API server endpoint is enabled"
  type        = bool
  default     = true
}

variable "public_access_cidrs" {
  description = "List of CIDR blocks that can access the Amazon EKS public API server endpoint. If empty, uses vpn_cidr."
  type        = list(string)
  default     = []
}

variable "access_config_authentication_mode" {
  description = "The authentication mode for the cluster. Valid values are CONFIG_MAP, API or API_AND_CONFIG_MAP"
  type        = string
  default     = "CONFIG_MAP"
}

# Security Group Configuration
variable "create_additional_security_group" {
  description = "Whether to create an additional security group for the EKS cluster"
  type        = bool
  default     = true
}

variable "additional_security_group_name" {
  description = "Name for the additional security group"
  type        = string
  default     = null
}

variable "additional_security_group_description" {
  description = "Description for the additional security group"
  type        = string
  default     = "Additional security group for EKS cluster"
}

variable "additional_security_group_rules" {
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

variable "vpc_id" {
  description = "VPC ID where the additional security group will be created"
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR block for security group rules"
  type        = string
}

variable "vpn_cidr" {
  description = "VPN CIDR block for security group rules (Hub VPN access)"
  type        = string
  default     = "172.16.0.0/21"
}

# Logging Configuration
variable "enabled_cluster_log_types" {
  description = "List of enabled EKS cluster log types"
  type        = list(string)
  default     = ["api", "audit", "authenticator", "controllerManager", "scheduler"]
}

# Node Group Configuration
variable "node_group_name" {
  description = "Name for the EKS node group"
  type        = string
  default     = null
}

variable "kubernetes_labels" {
  description = "Key-value mapping of Kubernetes labels to assign to the nodes"
  type        = map(string)
  default     = {}
}

variable "capacity_type" {
  description = "Type of capacity associated with the EKS Node Group. Valid values: ON_DEMAND, SPOT"
  type        = string
  default     = "ON_DEMAND"
}

variable "instance_types" {
  description = "List of instance types associated with the EKS Node Group"
  type        = list(string)
  default     = ["t3.medium"]
}

variable "ami_type" {
  description = "Type of Amazon Machine Image (AMI) associated with the EKS Node Group. Use AL2023_x86_64_STANDARD for EKS 1.34+"
  type        = string
  default     = "AL2023_x86_64_STANDARD"
}

variable "disk_size" {
  description = "Disk size in GiB for worker nodes"
  type        = number
  default     = 20
}

# Scaling Configuration
variable "desired_size" {
  description = "Desired number of nodes in the EKS Node Group"
  type        = number
  default     = 2
}

variable "max_size" {
  description = "Maximum number of nodes in the EKS Node Group"
  type        = number
  default     = 4
}

variable "min_size" {
  description = "Minimum number of nodes in the EKS Node Group"
  type        = number
  default     = 1
}

variable "max_unavailable" {
  description = "Maximum number of nodes unavailable at once during a version update"
  type        = number
  default     = 1
}

# Tags
variable "tags" {
  description = "A map of tags to assign to the resources"
  type        = map(string)
  default     = {}
}

# EKS Add-ons Configuration
variable "enable_coredns" {
  description = "Enable CoreDNS add-on"
  type        = bool
  default     = true
}

variable "enable_kube_proxy" {
  description = "Enable kube-proxy add-on"
  type        = bool
  default     = true
}

variable "enable_vpc_cni" {
  description = "Enable Amazon VPC CNI add-on"
  type        = bool
  default     = true
}

variable "enable_ebs_csi_driver" {
  description = "Enable Amazon EBS CSI Driver add-on"
  type        = bool
  default     = true
}

variable "enable_efs_csi_driver" {
  description = "Enable Amazon EFS CSI Driver add-on"
  type        = bool
  default     = false
}

variable "enable_cloudwatch_observability" {
  description = "Enable Amazon CloudWatch Observability add-on for container insights, metrics, and logs"
  type        = bool
  default     = false
}

variable "addons_versions" {
  description = "Map of add-on versions. Always pin versions explicitly - using latest can break app pods (e.g., CloudWatch Observability OTel injection)"
  type        = map(string)
  default     = {}
}

# =============================================================================
# Milvus Dedicated Node Group Configuration
# =============================================================================

variable "enable_milvus_node_group" {
  description = "Enable a dedicated node group for Milvus workloads"
  type        = bool
  default     = false
}

variable "milvus_node_group_name" {
  description = "Name for the Milvus EKS node group"
  type        = string
  default     = null
}

variable "milvus_instance_types" {
  description = "Instance types for the Milvus node group"
  type        = list(string)
  default     = ["r6i.xlarge"]
}

variable "milvus_disk_size" {
  description = "Disk size in GiB for Milvus worker nodes"
  type        = number
  default     = 200
}

variable "milvus_desired_size" {
  description = "Desired number of nodes in the Milvus node group"
  type        = number
  default     = 1
}

variable "milvus_max_size" {
  description = "Maximum number of nodes in the Milvus node group"
  type        = number
  default     = 2
}

variable "milvus_min_size" {
  description = "Minimum number of nodes in the Milvus node group"
  type        = number
  default     = 1
}