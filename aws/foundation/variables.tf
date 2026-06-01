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

variable "airid" {
  description = "Accenture AIR ID for cost allocation tagging"
  type        = string
  default     = "312826"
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
  description = "List of CIDR blocks that can access the Amazon EKS public API server endpoint. If empty, defaults to VPN CIDR only."
  type        = list(string)
  default     = []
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

variable "eks_enable_cloudwatch_observability" {
  description = "Enable Amazon CloudWatch Observability EKS add-on"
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

# =============================================================================
# WAF Configuration
# =============================================================================

variable "alb_enable_waf" {
  description = "Enable AWS WAF in monitoring (count-only) mode on the ALB"
  type        = bool
  default     = false
}

variable "alb_waf_log_retention_days" {
  description = "CloudWatch log retention for WAF logs in days"
  type        = number
  default     = 30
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
  default     = "8.5.1"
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

# Metrics Server
variable "enable_metrics_server" {
  description = "Enable Metrics Server for HPA and kubectl top support"
  type        = bool
  default     = false
}

variable "metrics_server_chart_version" {
  description = "Version of the Metrics Server Helm chart"
  type        = string
  default     = "3.12.1"
}

# =============================================================================
# Dynamic URL Configuration
# =============================================================================
# These variables enable dynamic URL construction using the pattern:
#   https://{environment_name}.{domain_name}/{service}
# Example: https://devops03.riai.accenture.com/keycloak
# =============================================================================

variable "domain_name" {
  description = "Base domain name for URL construction (e.g., 'riai.accenture.com'). URLs are derived as: {environment_name}.{domain_name}/{service}"
  type        = string
  default     = ""
}

variable "enable_https" {
  description = "Whether to use HTTPS for derived URLs. Set to false for development environments without SSL."
  type        = bool
  default     = true
}

# =============================================================================
# Keycloak Configuration
# =============================================================================

variable "keycloak_realm_name" {
  description = "Keycloak realm name for authentication configuration"
  type        = string
  default     = "riai-sec"
}

# =============================================================================
# NGINX Ingress Controller Configuration
# =============================================================================
# Deploys NGINX Ingress Controller behind the ALB with a single /api/* rule.
# Applications add their own K8s Ingress resources for sub-path routing.
# Requires alb_enable = true.
# =============================================================================

variable "nginx_ingress_enable" {
  description = "Enable NGINX Ingress Controller (requires alb_enable = true)"
  type        = bool
  default     = false
}

variable "nginx_ingress_chart_version" {
  description = "Version of the ingress-nginx Helm chart"
  type        = string
  default     = "4.10.0"
}

variable "nginx_ingress_namespace" {
  description = "Kubernetes namespace for the NGINX Ingress Controller"
  type        = string
  default     = "ingress-nginx"
}

variable "nginx_ingress_class_name" {
  description = "IngressClass name that applications reference in their Ingress manifests"
  type        = string
  default     = "nginx"
}

variable "nginx_ingress_node_port_http" {
  description = "Fixed NodePort for HTTP traffic (30000-32767)"
  type        = number
  default     = 30080
}

variable "nginx_ingress_node_port_https" {
  description = "Fixed NodePort for HTTPS traffic (30000-32767)"
  type        = number
  default     = 30443
}

variable "nginx_ingress_alb_rule_priority" {
  description = "Priority for the nginx-ingress ALB listener rule. Use high number (e.g., 49000) for default/catch-all behavior."
  type        = number
  default     = 49000
}

variable "nginx_ingress_alb_path_patterns" {
  description = "Path patterns for the ALB listener rule routed to NGINX. Use ['/*'] for default/catch-all behavior."
  type        = list(string)
  default     = ["/*"]
}

variable "nginx_ingress_replica_count" {
  description = "Number of NGINX Ingress Controller replicas"
  type        = number
  default     = 2
}

variable "nginx_ingress_requests_cpu" {
  description = "CPU request for NGINX Ingress Controller"
  type        = string
  default     = "100m"
}

variable "nginx_ingress_requests_memory" {
  description = "Memory request for NGINX Ingress Controller"
  type        = string
  default     = "128Mi"
}

variable "nginx_ingress_limits_cpu" {
  description = "CPU limit for NGINX Ingress Controller"
  type        = string
  default     = "500m"
}

variable "nginx_ingress_limits_memory" {
  description = "Memory limit for NGINX Ingress Controller"
  type        = string
  default     = "256Mi"
}

variable "nginx_ingress_hpa_enabled" {
  description = "Enable Horizontal Pod Autoscaler for NGINX Ingress Controller"
  type        = bool
  default     = false
}

variable "nginx_ingress_hpa_min_replicas" {
  description = "Minimum number of replicas for NGINX Ingress HPA"
  type        = number
  default     = 2
}

variable "nginx_ingress_hpa_max_replicas" {
  description = "Maximum number of replicas for NGINX Ingress HPA"
  type        = number
  default     = 10
}

variable "nginx_ingress_hpa_target_cpu" {
  description = "Target CPU utilization percentage for NGINX Ingress HPA"
  type        = number
  default     = 70
}

variable "nginx_ingress_hpa_target_memory" {
  description = "Target memory utilization percentage for NGINX Ingress HPA"
  type        = number
  default     = 80
}

# =============================================================================
# Prisma Cloud Defender Configuration
# =============================================================================
# Deploys Prisma Cloud Defender (Twistlock) as a DaemonSet for runtime security.
# Requires credentials from Prisma Cloud Console.
# =============================================================================

variable "enable_prisma_defender" {
  description = "Enable Prisma Cloud Defender deployment"
  type        = bool
  default     = false
}

# Prisma Defender Credentials (from GitHub Secrets via TF_VAR_)
variable "prisma_defender_service_parameter" {
  description = "Prisma Cloud service parameter (base64 encoded)"
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = !var.enable_prisma_defender || var.prisma_defender_service_parameter != ""
    error_message = "prisma_defender_service_parameter must not be empty when enable_prisma_defender is true. Provide via TF_VAR_prisma_defender_service_parameter."
  }
}

variable "prisma_defender_ca_pem" {
  description = "Defender CA certificate (base64 encoded)"
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = !var.enable_prisma_defender || var.prisma_defender_ca_pem != ""
    error_message = "prisma_defender_ca_pem must not be empty when enable_prisma_defender is true. Provide via TF_VAR_prisma_defender_ca_pem."
  }
}

variable "prisma_defender_client_cert_pem" {
  description = "Defender client certificate (base64 encoded)"
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = !var.enable_prisma_defender || var.prisma_defender_client_cert_pem != ""
    error_message = "prisma_defender_client_cert_pem must not be empty when enable_prisma_defender is true. Provide via TF_VAR_prisma_defender_client_cert_pem."
  }
}

variable "prisma_defender_client_key_pem" {
  description = "Defender client key (base64 encoded, encrypted)"
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = !var.enable_prisma_defender || var.prisma_defender_client_key_pem != ""
    error_message = "prisma_defender_client_key_pem must not be empty when enable_prisma_defender is true. Provide via TF_VAR_prisma_defender_client_key_pem."
  }
}

variable "prisma_defender_admission_cert_pem" {
  description = "Admission controller certificate (base64 encoded)"
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = !var.enable_prisma_defender || var.prisma_defender_admission_cert_pem != ""
    error_message = "prisma_defender_admission_cert_pem must not be empty when enable_prisma_defender is true. Provide via TF_VAR_prisma_defender_admission_cert_pem."
  }
}

variable "prisma_defender_admission_key_pem" {
  description = "Admission controller key (base64 encoded, encrypted)"
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = !var.enable_prisma_defender || var.prisma_defender_admission_key_pem != ""
    error_message = "prisma_defender_admission_key_pem must not be empty when enable_prisma_defender is true. Provide via TF_VAR_prisma_defender_admission_key_pem."
  }
}

variable "prisma_defender_install_bundle" {
  description = "Installation bundle for Defender (base64 encoded JSON from Prisma Cloud Console)"
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = !var.enable_prisma_defender || var.prisma_defender_install_bundle != ""
    error_message = "prisma_defender_install_bundle must not be empty when enable_prisma_defender is true. Provide via TF_VAR_prisma_defender_install_bundle."
  }
}

# =============================================================================
# Dynatrace Configuration
# =============================================================================
# Deploys Dynatrace Operator and DynKube resources for application
# monitoring on EKS.
# Requires API and data ingest tokens from Dynatrace tenant.
# =============================================================================

variable "enable_dynatrace" {
  description = "Enable Dynatrace operator deployment (Phase 1)"
  type        = bool
  default     = false
}

variable "enable_dynakube" {
  description = "Enable DynKube CR deployment (Phase 2 — requires operator to be deployed first)"
  type        = bool
  default     = false
}

variable "dynatrace_api_url" {
  description = "Dynatrace tenant API URL (e.g., https://<env-id>.live.dynatrace.com/api)"
  type        = string
  default     = ""

  validation {
    condition     = !var.enable_dynatrace || var.dynatrace_api_url != ""
    error_message = "dynatrace_api_url must not be empty when enable_dynatrace is true."
  }
}

variable "dynatrace_api_token" {
  description = "Dynatrace API token. Passed via -var from GitHub secret DYNATRACE_API_TOKEN."
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = !var.enable_dynatrace || var.dynatrace_api_token != ""
    error_message = "dynatrace_api_token must not be empty when enable_dynatrace is true. Provide via -var or TF_VAR_dynatrace_api_token."
  }
}

variable "dynatrace_data_ingest_token" {
  description = "Dynatrace data ingest token. Passed via -var from GitHub secret DYNATRACE_DATA_INGEST_TOKEN."
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = !var.enable_dynatrace || var.dynatrace_data_ingest_token != ""
    error_message = "dynatrace_data_ingest_token must not be empty when enable_dynatrace is true. Provide via -var or TF_VAR_dynatrace_data_ingest_token."
  }
}

variable "dynatrace_operator_chart_version" {
  description = "Dynatrace Operator Helm chart version"
  type        = string
  default     = "1.8.1"
}

variable "dynatrace_activegate_resources" {
  description = "Resource requests/limits for ActiveGate (routing, debugging)"
  type = object({
    requests_cpu    = string
    requests_memory = string
    limits_cpu      = string
    limits_memory   = string
  })
  default = {
    requests_cpu    = "500m"
    requests_memory = "4Gi"
    limits_cpu      = "2000m"
    limits_memory   = "4Gi"
  }
}

variable "dynatrace_activegate_replicas" {
  description = "Number of ActiveGate replicas"
  type        = number
  default     = 3
}

variable "dynatrace_enable_telemetry_ingest" {
  description = "Enable telemetry ingest (OTLP, Jaeger, StatsD, Zipkin)"
  type        = bool
  default     = true
}

variable "dynatrace_telemetry_ingest_protocols" {
  description = "Protocols to enable for telemetry ingest"
  type        = list(string)
  default     = ["jaeger", "otlp", "statsd", "zipkin"]
}

variable "dynatrace_enable_otel_collector" {
  description = "Enable Dynatrace OTel collector"
  type        = bool
  default     = true
}

variable "dynatrace_otel_collector_image" {
  description = "Dynatrace OTel collector image"
  type = object({
    repository = string
    tag        = string
  })
  default = {
    repository = "public.ecr.aws/dynatrace/dynatrace-otel-collector"
    tag        = "0.48.0"
  }
}

variable "dynatrace_enable_log_monitoring" {
  description = "Enable Dynatrace log monitoring"
  type        = bool
  default     = true
}

variable "dynatrace_log_monitoring_image" {
  description = "Dynatrace log monitoring image"
  type = object({
    repository = string
    tag        = string
  })
  default = {
    repository = "public.ecr.aws/dynatrace/dynatrace-logmodule"
    tag        = "1.335.58.20260423-145051"
  }
}

variable "dynatrace_injection_excluded_namespaces" {
  description = "Namespaces to exclude from Dynatrace OneAgent injection (opt-out model)"
  type        = list(string)
  default = [
    "amazon-cloudwatch",
    "cert-manager",
    "dynatrace",
    "external-dns",
    "knative-serving",
    "kourier-system",
    "kube-node-lease",
    "kube-public",
    "kube-system",
  ]
}

# =============================================================================
# Dynatrace S3 Log Forwarder Configuration
# =============================================================================
# Forwards ALB access logs from S3 to Dynatrace via Lambda.
# Requires ALB access logs to be enabled (alb_enable_access_logs = true).
# =============================================================================

variable "enable_dynatrace_s3_log_forwarder" {
  description = "Enable Dynatrace S3 log forwarder for ALB access logs"
  type        = bool
  default     = false
}

variable "dynatrace_s3_forwarder_image_tag" {
  description = "Image tag for the dynatrace-aws-s3-log-forwarder container in ECR"
  type        = string
  default     = "v0.6.7-x86_64"
}

variable "dynatrace_s3_forwarder_memory_size" {
  description = "Memory size in MB for the S3 log forwarder Lambda function"
  type        = number
  default     = 256
}

variable "dynatrace_s3_forwarder_max_concurrency" {
  description = "Maximum concurrent Lambda executions for the S3 log forwarder"
  type        = number
  default     = 10
}
