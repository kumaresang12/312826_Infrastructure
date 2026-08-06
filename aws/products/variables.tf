# =============================================================================
# Variables for Products Module
# =============================================================================

# -----------------------------------------------------------------------------
# Environment Configuration
# -----------------------------------------------------------------------------

variable "environment_name" {
  description = "Name of the environment (e.g., devops01, devops03, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Type of environment (sandbox, development, production)"
  type        = string
  default     = "development"

  validation {
    condition     = contains(["sandbox", "development", "production"], var.environment_type)
    error_message = "environment_type must be one of: sandbox, development, production"
  }
}

variable "aws_region" {
  description = "AWS region for deployment"
  type        = string
  default     = "us-east-1"
}

# -----------------------------------------------------------------------------
# Feature Flags - Enable/Disable Products
# -----------------------------------------------------------------------------

variable "enable_marketplace" {
  description = "Enable Marketplace product deployment"
  type        = bool
  default     = false
}

variable "enable_canvas" {
  description = "Enable Canvas product deployment"
  type        = bool
  default     = false
}

variable "enable_canvas_ide" {
  description = "Enable Canvas IDE (VSCode extension) product deployment"
  type        = bool
  default     = false
}

variable "canvas_ide_namespace" {
  description = "Kubernetes namespace where the Canvas IDE backend runs (used to scope the IRSA trust policy)"
  type        = string
  default     = "construct"
}

variable "canvas_ide_service_account_name" {
  description = "Kubernetes service account name for the Canvas IDE backend (used in the IRSA trust policy)"
  type        = string
  default     = "construct-asl"
}

variable "enable_control_tower" {
  description = "Enable Control Tower product deployment"
  type        = bool
  default     = false
}

variable "enable_enterprise_memory" {
  description = "Enable Enterprise Memory product deployment"
  type        = bool
  default     = false
}

variable "enable_integration_hub" {
  description = "Enable Integration Hub product deployment"
  type        = bool
  default     = false
}

variable "enable_ump" {
  description = "Enable UMP (Unified Marketing Platform) product deployment"
  type        = bool
  default     = false
}

variable "enable_tools" {
  description = "Enable Tools component Keycloak role/group/mappers deployment"
  type        = bool
  default     = false
}

variable "enable_connectors" {
  description = "Enable Connectors component Keycloak role/group/mappers deployment"
  type        = bool
  default     = false
}

variable "enable_construct" {
  description = "Enable Construct component Keycloak role/group/client deployment"
  type        = bool
  default     = false
}

# -----------------------------------------------------------------------------
# URL Configuration
# -----------------------------------------------------------------------------

variable "domain_name" {
  description = "Base domain name for URL construction (e.g., riai.rockwellautomation.com)"
  type        = string
  default     = ""
}

variable "enable_https" {
  description = "Whether to use HTTPS for URLs"
  type        = bool
  default     = true
}

variable "use_ssm_domain" {
  description = "Whether to read domain_name from SSM if not provided"
  type        = bool
  default     = true
}

# -----------------------------------------------------------------------------
# Keycloak Configuration
# -----------------------------------------------------------------------------

variable "keycloak_admin_password" {
  description = "Keycloak admin password for provider authentication. Passed from pipeline environment secrets."
  type        = string
  sensitive   = true
}

variable "keycloak_name_prefix" {
  description = "Prefix used for app-specific Keycloak role/group naming"
  type        = string
  default     = "312826-RIAI"
}

variable "keycloak_name_env_code" {
  description = "Environment code segment used in app-specific Keycloak role/group names"
  type        = string
  default     = "N"
}

variable "oidc_identity_provider_alias" {
  description = "Alias for external OIDC identity provider in Keycloak"
  type        = string
  default     = "accenture-oidc"
}

variable "oidc_identity_provider_mapper_sync_mode" {
  description = "Sync mode applied by identity provider mappers"
  type        = string
  default     = "FORCE"
}

# -----------------------------------------------------------------------------
# Marketplace Configuration
# -----------------------------------------------------------------------------

variable "marketplace_path" {
  description = "URL path for Marketplace (e.g., /marketplace)"
  type        = string
  default     = "/riai/marketplace"
}

# -----------------------------------------------------------------------------
# Canvas Configuration
# -----------------------------------------------------------------------------

variable "canvas_path" {
  description = "URL path for Canvas (e.g., /riai/canvas)"
  type        = string
  default     = "/riai/canvas"
}

variable "canvas_enable_irsa" {
  description = "Enable IRSA for the Canvas backend service account"
  type        = bool
  default     = false
}

variable "canvas_namespace" {
  description = "Kubernetes namespace where the Canvas backend runs (used to scope the IRSA trust policy)"
  type        = string
  default     = "canvas"
}

variable "canvas_service_account_name" {
  description = "Kubernetes service account name for the Canvas backend (used in the IRSA trust policy)"
  type        = string
  default     = "canvas-backend"
}

# -----------------------------------------------------------------------------
# Canvas Codegen-Apps Configuration
# ECS Fargate substrate that hosts user-provided codegen apps.
# Lives inside the Canvas submodule; gated by var.enable_canvas count AND
# var.enable_codegen_apps so Canvas can be deployed without the substrate.
# -----------------------------------------------------------------------------

variable "enable_codegen_apps" {
  description = "Enable the ECS Fargate substrate inside Canvas that hosts user-provided codegen apps."
  type        = bool
  default     = true
}

variable "codegen_apps_base_domain" {
  description = "Base domain for codegen-app host names. Pipelines compose <app>-<user>.<base-domain>. If empty, defaults to '$${environment_name}.apps.$${domain_name}'."
  type        = string
  default     = ""
}

variable "codegen_apps_acm_certificate_arn" {
  description = "ACM certificate ARN for the codegen-apps ALB HTTPS listener. Same mechanism as foundation — pass via -var from a GitHub Environment variable. Required when enable_codegen_apps is true."
  type        = string
  default     = ""
}

variable "codegen_apps_alb_ingress_cidr_blocks" {
  description = "CIDR blocks allowed to reach the codegen-apps ALB on 80/443."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "codegen_apps_log_retention_days" {
  description = "CloudWatch retention (days) for the shared codegen-apps log group."
  type        = number
  default     = 30
}

variable "codegen_apps_enable_fargate_spot" {
  description = "Add FARGATE_SPOT to the codegen-apps cluster's capacity providers. Default true; suitable for non-prod."
  type        = bool
  default     = true
}

variable "codegen_apps_container_insights" {
  description = "Enable Container Insights on the codegen-apps ECS cluster."
  type        = bool
  default     = true
}

# -----------------------------------------------------------------------------
# Control Tower Configuration
# -----------------------------------------------------------------------------

variable "control_tower_path" {
  description = "URL path for Control Tower (e.g., /riai/control-tower)"
  type        = string
  default     = "/riai/control-tower"
}

# -----------------------------------------------------------------------------
# Enterprise Memory Configuration
# -----------------------------------------------------------------------------

variable "enterprise_memory_path" {
  description = "URL path for Enterprise Memory (e.g., /riai/enterprise-memory)"
  type        = string
  default     = "/riai/enterprise-memory"
}

# -----------------------------------------------------------------------------
# Integration Hub Configuration
# -----------------------------------------------------------------------------

variable "integration_hub_path" {
  description = "URL path for Integration Hub (e.g., /integration-hub)"
  type        = string
  default     = "/riai/integration-hub"
}

variable "enable_ih_agents_eks" {
  description = "Deploy a dedicated EKS cluster for IH-Agents (replaces ECS-based ih-agents)"
  type        = bool
  default     = false
}

variable "ih_agents_eks_kubernetes_version" {
  description = "Kubernetes version for the IH-Agents EKS cluster"
  type        = string
  default     = "1.34"
}

variable "ih_agents_eks_instance_types" {
  description = "EC2 instance types for the IH-Agents EKS node group"
  type        = list(string)
  default     = ["r6i.xlarge"]
}

variable "ih_agents_eks_ami_type" {
  description = "AMI type for IH-Agents EKS node group"
  type        = string
  default     = "AL2023_x86_64_STANDARD"
}

variable "ih_agents_eks_capacity_type" {
  description = "Capacity type for the IH-Agents EKS node group (ON_DEMAND or SPOT)"
  type        = string
  default     = "ON_DEMAND"
}

variable "ih_agents_eks_desired_size" {
  description = "Desired number of nodes in the IH-Agents EKS node group"
  type        = number
  default     = 2
}

variable "ih_agents_eks_max_size" {
  description = "Maximum number of nodes in the IH-Agents EKS node group"
  type        = number
  default     = 4
}

variable "ih_agents_eks_min_size" {
  description = "Minimum number of nodes in the IH-Agents EKS node group"
  type        = number
  default     = 2
}

variable "ih_agents_eks_disk_size" {
  description = "Disk size in GiB for IH-Agents EKS worker nodes"
  type        = number
  default     = 50
}

variable "ih_agents_eks_enable_cloudwatch_observability" {
  description = "Enable CloudWatch Observability add-on on the IH-Agents EKS cluster"
  type        = bool
  default     = true
}

variable "ih_agents_eks_addons_versions" {
  description = "Pinned add-on versions for the IH-Agents EKS cluster"
  type        = map(string)
  default = {
    "amazon-cloudwatch-observability" = "v4.10.3-eksbuild.1"
    "coredns"                         = "v1.12.3-eksbuild.1"
    "kube-proxy"                      = "v1.34.0-eksbuild.2"
    "vpc-cni"                         = "v1.20.4-eksbuild.2"
    "aws-ebs-csi-driver"              = "v1.56.0-eksbuild.1"
  }
}

variable "ih_agents_acm_certificate_arn" {
  description = "ACM certificate ARN for the ih agents ALB HTTPS listener. Same mechanism as foundation — pass via -var from a GitHub Environment variable. Required when enable_ih_agents is true."
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# UMP Configuration
# -----------------------------------------------------------------------------

variable "ump_path" {
  description = "URL path for UMP (e.g., /riai/ump)"
  type        = string
  default     = "/riai/ump"
}

# -----------------------------------------------------------------------------
# Construct Configuration
# -----------------------------------------------------------------------------

variable "construct_path" {
  description = "URL path for Construct (e.g., /riai/construct)"
  type        = string
  default     = "/riai/construct"
}

variable "construct_vscode_callback_uri" {
  description = "VSCode callback URI for Construct OIDC client (e.g., vscode://accenture.construct/auth/callback)"
  type        = string
  default     = "vscode://accenture.construct/auth/callback"
}

# -----------------------------------------------------------------------------
# Tagging
# -----------------------------------------------------------------------------

variable "client_id" {
  description = "Client identifier for resource naming"
  type        = string
  default     = "riai"
}

variable "product" {
  description = "Product name for tagging"
  type        = string
  default     = "RIAI"
}

variable "owner" {
  description = "Owner of the resources"
  type        = string
  default     = "Platform Team"
}

variable "managed_by" {
  description = "Tool or team managing these resources"
  type        = string
  default     = "OpenTofu"
}

variable "tags" {
  description = "Additional tags to apply to all resources"
  type        = map(string)
  default     = {}
}
