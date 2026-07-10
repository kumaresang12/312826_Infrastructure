variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
}

variable "cluster_endpoint" {
  description = "Endpoint for EKS cluster API server"
  type        = string
}

variable "cluster_certificate_authority_data" {
  description = "Base64 encoded certificate data required to communicate with the cluster"
  type        = string
}

variable "oidc_provider_arn" {
  description = "ARN of the OIDC Provider for EKS"
  type        = string
}

variable "oidc_provider_url" {
  description = "URL of the OIDC Provider for EKS (without https://)"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID where the EKS cluster is deployed"
  type        = string
}

variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "tags" {
  description = "Tags to apply to resources"
  type        = map(string)
  default     = {}
}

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

# Storage Classes
variable "create_default_storage_class" {
  description = "Create default encrypted storage classes (gp3-encrypted as default, gp2-encrypted as alternative)"
  type        = bool
  default     = true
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

# Stakater Reloader
variable "enable_reloader" {
  description = "Enable Stakater Reloader for automatic rolling updates when ConfigMaps/Secrets change. Works with ASCP to restart pods when synced secrets are updated."
  type        = bool
  default     = true
}

variable "reloader_chart_version" {
  description = "Version of the Stakater Reloader Helm chart"
  type        = string
  default     = "1.0.72"
}

variable "reloader_namespace" {
  description = "Namespace to deploy Reloader into"
  type        = string
  default     = "reloader"
}

variable "reloader_watch_globally" {
  description = "Watch ConfigMaps/Secrets in all namespaces"
  type        = bool
  default     = true
}

variable "reloader_auto_reload_all" {
  description = "Automatically reload all Deployments/StatefulSets/DaemonSets when their ConfigMaps/Secrets change. If false, only resources with reloader annotations are reloaded."
  type        = bool
  default     = false
}

# AWS Secrets Store CSI Driver (Helm Installation)
variable "secrets_store_csi_driver_chart_version" {
  description = "Version of the secrets-store-csi-driver Helm chart"
  type        = string
  default     = "1.4.4"
}

variable "secrets_store_csi_provider_aws_chart_version" {
  description = "Version of the secrets-store-csi-driver-provider-aws Helm chart"
  type        = string
  default     = "0.3.9"
}

variable "secrets_store_csi_namespace" {
  description = "Namespace to deploy the Secrets Store CSI Driver into"
  type        = string
  default     = "kube-system"
}

variable "secrets_store_csi_enable_rotation" {
  description = "Enable automatic secret rotation. When enabled, the driver periodically re-fetches secrets and updates mounted files and synced K8s Secrets."
  type        = bool
  default     = true
}

variable "secrets_store_csi_rotation_poll_interval" {
  description = "How often to poll for secret updates (e.g., '2m', '5m'). Only applies when rotation is enabled."
  type        = string
  default     = "2m"
}
