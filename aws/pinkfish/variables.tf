variable "aws_region" {
  description = "AWS region for the regional Pinkfish resources."
  type        = string
  default     = "us-east-1"
}

variable "expected_aws_account_id" {
  description = "AWS account that may own this root."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.expected_aws_account_id))
    error_message = "expected_aws_account_id must be a 12-digit account ID."
  }
}

variable "environment_name" {
  description = "Repository environment name used in SSM paths and tags."
  type        = string
  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,30}[a-z0-9]$", var.environment_name))
    error_message = "environment_name must be 3-32 lowercase letters, digits, or hyphens."
  }
}

variable "environment_type" {
  description = "Cost and resilience profile."
  type        = string
  validation {
    condition     = contains(["sandbox", "development", "test", "performance", "production"], var.environment_type)
    error_message = "environment_type must be sandbox, development, test, performance, or production."
  }
}

variable "client_id" {
  type    = string
  default = "312826"
}

variable "product" {
  type    = string
  default = "RIAI"
}

variable "owner" {
  type    = string
  default = "pinkfish"
}

variable "managed_by" {
  type    = string
  default = "OpenTofu"
}

variable "tags" {
  type    = map(string)
  default = {}
}

variable "name_prefix" {
  description = "Optional prefix. Empty preserves existing pinkconnect/mcpfarm names for import."
  type        = string
  default     = ""
  validation {
    condition     = var.name_prefix == "" || (length(var.name_prefix) <= 15 && can(regex("^[a-z0-9-]+$", var.name_prefix)))
    error_message = "name_prefix must use at most 15 lowercase letters, digits, or hyphens."
  }
}

variable "vpc_cidr" {
  type    = string
  default = "10.40.0.0/16"
  validation {
    condition     = can(cidrnetmask(var.vpc_cidr))
    error_message = "vpc_cidr must be valid IPv4 CIDR notation."
  }
}

variable "availability_zones" {
  type    = list(string)
  default = ["us-east-1a", "us-east-1b"]
  validation {
    condition     = length(var.availability_zones) == 2 && length(distinct(var.availability_zones)) == 2
    error_message = "Exactly two distinct availability zones are required."
  }
}

variable "public_subnet_cidrs" {
  type    = list(string)
  default = ["10.40.0.0/24", "10.40.1.0/24"]
  validation {
    condition     = length(var.public_subnet_cidrs) == 2 && alltrue([for cidr in var.public_subnet_cidrs : can(cidrnetmask(cidr))])
    error_message = "Exactly two valid public subnet CIDRs are required."
  }
}

variable "private_subnet_cidrs" {
  type    = list(string)
  default = ["10.40.10.0/24", "10.40.11.0/24"]
  validation {
    condition     = length(var.private_subnet_cidrs) == 2 && alltrue([for cidr in var.private_subnet_cidrs : can(cidrnetmask(cidr))])
    error_message = "Exactly two valid private subnet CIDRs are required."
  }
}

variable "nat_gateway_count" {
  type    = number
  default = 1
  validation {
    condition     = contains([1, 2], var.nat_gateway_count)
    error_message = "nat_gateway_count must be one or two."
  }
}

variable "allowed_alb_ingress_cidrs" {
  type    = list(string)
  default = ["0.0.0.0/0"]
  validation {
    condition     = length(var.allowed_alb_ingress_cidrs) > 0 && alltrue([for cidr in var.allowed_alb_ingress_cidrs : can(cidrnetmask(cidr))])
    error_message = "allowed_alb_ingress_cidrs must contain valid CIDRs."
  }
}

variable "enable_vpc_endpoints" {
  type    = bool
  default = false
}

variable "vpc_interface_endpoints" {
  type    = set(string)
  default = ["ecr.api", "ecr.dkr", "ssm", "secretsmanager", "logs", "kms"]
}

variable "enable_vpc_flow_logs" {
  type    = bool
  default = true
}

variable "flow_log_retention_days" {
  type    = number
  default = 30
}

variable "pinkconnect_ecr_repository_name" {
  type    = string
  default = "pinkconnect"
}

variable "mcpfarm_ecr_repository_name" {
  type    = string
  default = "mcpfarm"
}

variable "ecr_image_retention_count" {
  type    = number
  default = 25
}

variable "regional_certificate_arn" {
  description = "Existing ACM certificate ARN used by both ALBs."
  type        = string
  validation {
    condition     = can(regex("^arn:[^:]+:acm:[^:]+:[0-9]{12}:certificate/.+$", var.regional_certificate_arn))
    error_message = "regional_certificate_arn must be an ACM certificate ARN."
  }
}

variable "route53_zone_id" {
  type    = string
  default = ""
}

variable "enable_route53" {
  type    = bool
  default = true
}

variable "pinkconnect_hostname" {
  type    = string
  default = ""
  validation {
    condition     = var.pinkconnect_hostname == "" || can(regex("^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?(?:\\.[a-z0-9](?:[a-z0-9-]*[a-z0-9])?)+$", var.pinkconnect_hostname))
    error_message = "pinkconnect_hostname must be empty or a valid lowercase DNS name."
  }
}

variable "pinkconnect_origin_hostname" {
  description = "Separate ALB origin DNS name, required only with CloudFront."
  type        = string
  default     = ""
  validation {
    condition     = var.pinkconnect_origin_hostname == "" || can(regex("^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?(?:\\.[a-z0-9](?:[a-z0-9-]*[a-z0-9])?)+$", var.pinkconnect_origin_hostname))
    error_message = "pinkconnect_origin_hostname must be empty or a valid lowercase DNS name."
  }
}

variable "mcpfarm_hostname" {
  type    = string
  default = ""
  validation {
    condition     = var.mcpfarm_hostname == "" || can(regex("^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?(?:\\.[a-z0-9](?:[a-z0-9-]*[a-z0-9])?)+$", var.mcpfarm_hostname))
    error_message = "mcpfarm_hostname must be empty or a valid lowercase DNS name."
  }
}

variable "mcpfarm_aliases" {
  type    = set(string)
  default = []
}

variable "enable_cloudfront" {
  type    = bool
  default = false
}

variable "cloudfront_certificate_arn" {
  description = "Existing us-east-1 ACM certificate for the PinkConnect distribution."
  type        = string
  default     = ""
}

variable "cloudfront_price_class" {
  type    = string
  default = "PriceClass_100"
}

variable "enable_kms" {
  description = "Use customer-managed keys for infrastructure and logs."
  type        = bool
  default     = false
}

variable "kms_deletion_window_days" {
  type    = number
  default = 30
}

variable "pinkconnect" {
  description = "PinkConnect Fargate service sizing and health settings."
  type = object({
    cpu            = number
    memory         = number
    container_port = number
    desired_count  = number
    min_count      = number
    max_count      = number
    health_path    = string
    health_matcher = string
  })
  default = {
    cpu            = 512
    memory         = 1024
    container_port = 8090
    desired_count  = 1
    min_count      = 1
    max_count      = 3
    health_path    = "/health/ready"
    health_matcher = "200"
  }
  validation {
    condition     = var.pinkconnect.container_port > 0 && var.pinkconnect.container_port < 65536 && var.pinkconnect.min_count <= var.pinkconnect.desired_count && var.pinkconnect.desired_count <= var.pinkconnect.max_count && startswith(var.pinkconnect.health_path, "/") && can(regex("^[0-9]{3}(?:-[0-9]{3})?(?:,[0-9]{3}(?:-[0-9]{3})?)*$", var.pinkconnect.health_matcher))
    error_message = "PinkConnect port, scaling counts, or health path are invalid."
  }
}

variable "mcpfarm" {
  description = "MCPfarm Fargate service sizing and health settings."
  type = object({
    cpu            = number
    memory         = number
    container_port = number
    desired_count  = number
    min_count      = number
    max_count      = number
    health_path    = string
    health_matcher = string
  })
  default = {
    cpu            = 512
    memory         = 1024
    container_port = 3020
    desired_count  = 1
    min_count      = 1
    max_count      = 3
    health_path    = "/"
    health_matcher = "200-499"
  }
  validation {
    condition     = var.mcpfarm.container_port > 0 && var.mcpfarm.container_port < 65536 && var.mcpfarm.min_count <= var.mcpfarm.desired_count && var.mcpfarm.desired_count <= var.mcpfarm.max_count && startswith(var.mcpfarm.health_path, "/") && can(regex("^[0-9]{3}(?:-[0-9]{3})?(?:,[0-9]{3}(?:-[0-9]{3})?)*$", var.mcpfarm.health_matcher))
    error_message = "MCPfarm port, scaling counts, or health path are invalid."
  }
}

variable "enable_fargate_spot" {
  type    = bool
  default = false
}

variable "container_insights" {
  type    = bool
  default = false
}

variable "log_retention_days" {
  type    = number
  default = 30
}

variable "autoscaling_cpu_target" {
  type    = number
  default = 70
}

variable "autoscaling_memory_target" {
  type    = number
  default = 80
}

variable "autoscaling_scale_in_cooldown" {
  type    = number
  default = 300
}

variable "autoscaling_scale_out_cooldown" {
  type    = number
  default = 60
}

variable "pinkconnect_auth_mode" {
  type    = string
  default = "jwt"
}

variable "pinkconnect_jwks_url" {
  type    = string
  default = ""
}

variable "pinkconnect_jwt_issuer" {
  type    = string
  default = ""
}

variable "pinkconnect_jwt_audience" {
  type    = string
  default = ""
}

variable "pinkconnect_callback_path" {
  type    = string
  default = "/oauth/callback"
}

variable "pinkconnect_secret_store_prefix" {
  description = "Secrets Manager prefix used for application-created connection secrets."
  type        = string
  default     = "pinkconnect"
}

variable "pinkconnect_usage_tracking_enabled" {
  type    = bool
  default = false
}

variable "mcpfarm_rate_limiter_backend" {
  type    = string
  default = "memory"
}

variable "deployment_mode" {
  description = "bootstrap creates only ECR/KMS prerequisites; full deploys the complete platform."
  type        = string
  default     = "full"
  validation {
    condition     = contains(["bootstrap", "full"], var.deployment_mode)
    error_message = "deployment_mode must be bootstrap or full."
  }
}

variable "runtime_ssm_parameter_names" {
  description = "SecureString names only. Values are never read by OpenTofu."
  type = object({
    mongodb_uri                   = optional(string)
    admin_token                   = optional(string)
    oauth_encryption_key          = optional(string)
    token_encryption_key          = optional(string)
    jwt_public_key                = optional(string)
    upstash_ratelimit_redis_url   = optional(string)
    upstash_ratelimit_redis_token = optional(string)
  })
  default = {}
  validation {
    condition = alltrue([
      for name in compact(values(var.runtime_ssm_parameter_names)) :
      startswith(name, "/") && !can(regex("[[:space:]]", name))
    ])
    error_message = "Runtime SSM parameter names must be absolute paths without whitespace."
  }
}

variable "runtime_ssm_kms_key_arns" {
  description = "Additional customer-managed KMS keys that encrypt external runtime SecureStrings."
  type        = set(string)
  default     = []
  validation {
    condition     = alltrue([for arn in var.runtime_ssm_kms_key_arns : can(regex("^arn:[^:]+:kms:[^:]+:[0-9]{12}:key/.+$", arn))])
    error_message = "runtime_ssm_kms_key_arns must contain KMS key ARNs."
  }
}

variable "docdb_cluster_identifier" {
  type    = string
  default = "pinkconnect-docdb"
}

variable "docdb_database_name" {
  type    = string
  default = "pinkconnect"
}

variable "docdb_master_username" {
  type    = string
  default = "pinkconnect"
}

variable "docdb_engine_version" {
  type    = string
  default = "5.0.0"
}

variable "docdb_instance_class" {
  type    = string
  default = "db.t3.medium"
}

variable "docdb_instance_count" {
  type    = number
  default = 1
  validation {
    condition     = var.docdb_instance_count >= 1 && var.docdb_instance_count <= 16
    error_message = "docdb_instance_count must be between one and sixteen."
  }
}

variable "docdb_backup_retention_days" {
  type    = number
  default = 7
}

variable "docdb_preferred_backup_window" {
  type    = string
  default = "07:00-08:00"
}

variable "docdb_preferred_maintenance_window" {
  type    = string
  default = "sun:09:00-sun:10:00"
}

variable "docdb_deletion_protection" {
  type    = bool
  default = false
}

variable "docdb_apply_immediately" {
  type    = bool
  default = false
}

variable "enable_waf" {
  type    = bool
  default = false
}

variable "enable_cloudfront_waf" {
  type    = bool
  default = false
}

variable "waf_rate_limit" {
  type    = number
  default = 2000
}

variable "waf_log_retention_days" {
  type    = number
  default = 30
}

variable "enable_alb_access_logs" {
  type    = bool
  default = false
}

variable "enable_cloudfront_access_logs" {
  type    = bool
  default = false
}

variable "cloudfront_logs_bucket_domain_name" {
  description = "S3 bucket domain name for legacy CloudFront standard logs."
  type        = string
  default     = ""
}

variable "enable_alb_deletion_protection" {
  type    = bool
  default = false
}

variable "alb_access_logs_bucket" {
  type    = string
  default = ""
}

variable "enable_backup" {
  type    = bool
  default = false
}

variable "enable_backup_vault_lock" {
  description = "Enable AWS Backup Vault Lock after recovery and retention behavior has been rehearsed."
  type        = bool
  default     = false
}

variable "backup_vault_name" {
  type    = string
  default = "pinkfish"
}

variable "backup_schedule" {
  type    = string
  default = "cron(0 5 ? * * *)"
}

variable "backup_retention_days" {
  type    = number
  default = 35
}

variable "backup_copy_destination_vault_arn" {
  description = "Existing destination-region backup vault ARN; empty disables copying."
  type        = string
  default     = ""
}

variable "backup_copy_retention_days" {
  type    = number
  default = 90
}

variable "enable_alarms" {
  type    = bool
  default = false
}

variable "alarm_notification_topic_arn" {
  type    = string
  default = ""
}

variable "alb_5xx_threshold" {
  type    = number
  default = 5
}

variable "alb_latency_threshold_seconds" {
  type    = number
  default = 2
}

variable "docdb_connections_threshold" {
  type    = number
  default = 400
}

variable "docdb_freeable_memory_threshold_bytes" {
  type    = number
  default = 536870912
}

# =============================================================================
# Admin App (EC2)
# =============================================================================

variable "enable_admin_app" {
  description = "Deploy the Pinkfish admin app on EC2."
  type        = bool
  default     = true
}

variable "vpn_cidr" {
  description = "VPN CIDR for SSH and admin app access."
  type        = string
  default     = "172.16.0.0/21"
  validation {
    condition     = can(cidrnetmask(var.vpn_cidr))
    error_message = "vpn_cidr must be valid CIDR notation."
  }
}

variable "admin_app_instance_type" {
  description = "EC2 instance type for the admin app."
  type        = string
  default     = "t3.small"
}

variable "admin_app_key_name" {
  description = "EC2 key pair name for SSH access. Empty disables key-based SSH (use SSM Session Manager)."
  type        = string
  default     = ""
}

# =============================================================================
# Transit Gateway Configuration
# =============================================================================

variable "enable_transit_gateway" {
  description = "Enable Transit Gateway for VPN connectivity"
  type        = bool
  default     = false
}

variable "tgw_amazon_side_asn" {
  description = "Amazon side ASN for the Transit Gateway"
  type        = number
  default     = 64512
}

variable "hub_transit_gateway_id" {
  description = "Transit Gateway ID in the hub account (where VPN terminates)"
  type        = string
  default     = ""
}

variable "hub_account_id" {
  description = "AWS account ID of the hub account (for TGW peering)"
  type        = string
  default     = ""
}
