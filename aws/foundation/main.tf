# Configure the AWS Provider
provider "aws" {
  region = var.aws_region
  #profile = "coe_test"

  ignore_tags {
    keys = ["EnvironmentType"]
  }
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
      #args = ["eks", "get-token", "--cluster-name", local.eks_cluster_name, "--region", var.aws_region, "--profile", "coe_test"]
      args = ["eks", "get-token", "--cluster-name", local.eks_cluster_name, "--region", var.aws_region]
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
    #args = ["eks", "get-token", "--cluster-name", local.eks_cluster_name, "--region", var.aws_region, "--profile", "coe_test"]
    args = ["eks", "get-token", "--cluster-name", local.eks_cluster_name, "--region", var.aws_region]
  }
}

# =============================================================================
# Application Infrastructure Modules
# Network infrastructure (VPC, Subnets, NAT Gateway) is provided by Phase1
# These modules use the subnet IDs from Phase1's network.tfvars
# =============================================================================

# EKS Module
module "eks" {
  source = "./modules/eks"

  cluster_name       = local.eks_cluster_name
  kubernetes_version = var.kubernetes_version

  # Use EKS subnets (resolved from SSM or variables)
  subnet_ids = local.resolved_eks_subnet_ids

  # Use EKS subnets for worker nodes
  node_subnet_ids = local.resolved_eks_subnet_ids

  # Access configuration
  endpoint_private_access = var.eks_endpoint_private_access
  endpoint_public_access  = var.eks_endpoint_public_access
  # Note: public_access_cidrs must contain only public IPs - private CIDRs (RFC 1918) are not allowed by AWS
  public_access_cidrs               = var.eks_public_access_cidrs
  access_config_authentication_mode = var.eks_access_config_authentication_mode

  # Security Group configuration
  vpc_id                           = local.resolved_vpc_id
  vpc_cidr                         = local.resolved_vpc_cidr
  vpn_cidr                         = var.vpn_cidr
  create_additional_security_group = var.eks_create_additional_security_group
  additional_security_group_name   = var.eks_additional_security_group_name
  additional_security_group_rules  = var.eks_additional_security_group_rules

  # Node group configuration
  node_group_name   = var.eks_node_group_name
  kubernetes_labels = var.eks_kubernetes_labels
  capacity_type     = var.eks_capacity_type
  instance_types    = var.eks_instance_types
  ami_type          = var.ami_type
  desired_size      = var.eks_desired_size
  max_size          = var.eks_max_size
  min_size          = var.eks_min_size
  disk_size         = var.eks_disk_size

  # EKS Add-ons configuration
  enable_coredns                  = var.eks_enable_coredns
  enable_kube_proxy               = var.eks_enable_kube_proxy
  enable_vpc_cni                  = var.eks_enable_vpc_cni
  enable_ebs_csi_driver           = var.eks_enable_ebs_csi_driver
  enable_efs_csi_driver           = var.eks_enable_efs_csi_driver
  enable_cloudwatch_observability = var.eks_enable_cloudwatch_observability
  addons_versions                 = var.eks_addons_versions

  tags = local.common_tags
}

# EFS Module
module "efs" {
  count  = var.efs_enable ? 1 : 0
  source = "./modules/efs"

  # Naming configuration
  efs_name = local.efs_name

  # Network configuration
  vpc_id = local.resolved_vpc_id

  # Use EKS subnets for EFS mount targets (where the workloads will run)
  subnet_ids = local.resolved_eks_subnet_ids

  # EFS configuration
  performance_mode                = var.efs_performance_mode
  throughput_mode                 = var.efs_throughput_mode
  provisioned_throughput_in_mibps = var.efs_provisioned_throughput_in_mibps
  encrypted                       = var.efs_encrypted

  # Security configuration - allow access from VPC CIDR
  create_security_group = true
  allowed_cidr_blocks   = [local.resolved_vpc_cidr]

  # Backup and lifecycle configuration
  enable_backup_policy = var.efs_enable_backup_policy
  lifecycle_policy     = var.efs_lifecycle_policy

  tags = local.common_tags
}

# =============================================================================
# S3 Bucket for ALB Access Logs
# =============================================================================
# Use the aws_elb_service_account data source so that the correct ELB account ID
# is resolved automatically for any region without manual map maintenance.
# https://docs.aws.amazon.com/elasticloadbalancing/latest/application/enable-access-logging.html
data "aws_elb_service_account" "main" {}

resource "aws_s3_bucket" "alb_logs" {
  count = var.alb_enable && var.alb_enable_access_logs ? 1 : 0

  bucket = local.alb_logs_bucket_name

  tags = merge(local.common_tags, {
    Name        = local.alb_logs_bucket_name
    Description = "ALB access logs storage"
  })
}

resource "aws_s3_bucket_versioning" "alb_logs" {
  count = var.alb_enable && var.alb_enable_access_logs ? 1 : 0

  bucket = aws_s3_bucket.alb_logs[0].id

  versioning_configuration {
    status = "Disabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "alb_logs" {
  count = var.alb_enable && var.alb_enable_access_logs ? 1 : 0

  bucket = aws_s3_bucket.alb_logs[0].id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "alb_logs" {
  count = var.alb_enable && var.alb_enable_access_logs ? 1 : 0

  bucket = aws_s3_bucket.alb_logs[0].id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "alb_logs" {
  count = var.alb_enable && var.alb_enable_access_logs ? 1 : 0

  bucket = aws_s3_bucket.alb_logs[0].id

  rule {
    id     = "delete-old-logs"
    status = "Enabled"

    # Empty filter applies to all objects in the bucket
    filter {}

    expiration {
      days = 90
    }
  }
}

resource "aws_s3_bucket_policy" "alb_logs" {
  count = var.alb_enable && var.alb_enable_access_logs ? 1 : 0

  bucket = aws_s3_bucket.alb_logs[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AWSLogDeliveryWrite"
        Effect = "Allow"
        Principal = {
          AWS = data.aws_elb_service_account.main.arn
        }
        Action   = "s3:PutObject"
        Resource = "${aws_s3_bucket.alb_logs[0].arn}/*"
      },
      {
        Sid    = "AWSLogDeliveryAclCheck"
        Effect = "Allow"
        Principal = {
          Service = "elasticloadbalancing.amazonaws.com"
        }
        Action   = "s3:GetBucketAcl"
        Resource = aws_s3_bucket.alb_logs[0].arn
      },
      {
        Sid    = "ForceSSLOnlyAccess"
        Effect = "Deny"
        Principal = {
          AWS = "*"
        }
        Action = "s3:*"
        Resource = [
          aws_s3_bucket.alb_logs[0].arn,
          "${aws_s3_bucket.alb_logs[0].arn}/*"
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      }
    ]
  })
}

# Application Load Balancer Module
module "alb" {
  count  = var.alb_enable ? 1 : 0
  source = "./modules/alb"

  # Naming configuration
  name = local.alb_name

  # Network configuration
  vpc_id         = local.resolved_vpc_id
  vpc_cidr_block = local.resolved_vpc_cidr
  subnet_ids     = local.resolved_gateway_subnet_ids


  # ALB configuration
  internal                   = var.alb_internal
  enable_deletion_protection = var.alb_enable_deletion_protection

  # Security configuration
  create_security_group = var.alb_create_security_group
  ingress_cidr_blocks   = var.alb_ingress_cidr_blocks
  security_group_ids    = [module.eks.cluster_security_group_id]

  # SSL/TLS configuration
  certificate_arn = var.alb_certificate_arn
  ssl_policy      = var.alb_ssl_policy

  # Access logs configuration
  # Use dynamically created S3 bucket if access logs are enabled
  enable_access_logs = var.alb_enable_access_logs
  access_logs_bucket = var.alb_enable_access_logs ? local.alb_logs_bucket_name : var.alb_access_logs_bucket
  access_logs_prefix = var.alb_access_logs_prefix

  # WAF configuration
  enable_waf             = var.alb_enable_waf
  waf_log_retention_days = var.alb_waf_log_retention_days


  tags = local.common_tags

  airid = var.airid

  depends_on = [
    module.eks,
    aws_s3_bucket.alb_logs
  ]
}

# Helm Add-ons Module
module "helm_addons" {
  source = "./modules/helm_addons"

  # Cluster information
  cluster_name                       = local.eks_cluster_name
  cluster_endpoint                   = module.eks.cluster_endpoint
  cluster_certificate_authority_data = module.eks.cluster_certificate_authority_data
  oidc_provider_arn                  = module.eks.oidc_provider_arn
  oidc_provider_url                  = module.eks.oidc_provider_url
  vpc_id                             = local.resolved_vpc_id
  aws_region                         = var.aws_region

  # AWS Load Balancer Controller
  enable_aws_load_balancer_controller        = var.enable_aws_load_balancer_controller
  aws_load_balancer_controller_chart_version = var.aws_load_balancer_controller_chart_version

  # ExternalDNS
  enable_external_dns         = var.enable_external_dns
  external_dns_chart_version  = var.external_dns_chart_version
  external_dns_domain_filters = var.external_dns_domain_filters
  external_dns_source         = var.external_dns_source

  # cert-manager
  enable_cert_manager         = var.enable_cert_manager
  cert_manager_chart_version  = var.cert_manager_chart_version
  cert_manager_email          = var.cert_manager_email
  cert_manager_enable_route53 = var.cert_manager_enable_route53

  # Cluster Autoscaler
  enable_cluster_autoscaler        = var.enable_cluster_autoscaler
  cluster_autoscaler_chart_version = var.cluster_autoscaler_chart_version
  cluster_autoscaler_image_tag     = var.cluster_autoscaler_image_tag

  # Metrics Server
  enable_metrics_server        = var.enable_metrics_server
  metrics_server_chart_version = var.metrics_server_chart_version

  tags = local.common_tags

  depends_on = [
    module.eks,
    module.eks.access_entry_created
  ]
}

# =============================================================================
# NGINX Ingress Controller Module
# =============================================================================
# Deploys NGINX Ingress Controller behind the Terraform-managed ALB.
# Provides a single /api/* entry point - individual applications define their
# own Kubernetes Ingress resources for sub-path routing.
# Requires both ALB and this feature to be enabled.
# =============================================================================
module "nginx_ingress" {
  count  = var.alb_enable && var.nginx_ingress_enable ? 1 : 0
  source = "./modules/nginx_ingress"

  # Naming
  name_prefix = local.name_prefix

  # Helm chart
  chart_version      = var.nginx_ingress_chart_version
  namespace          = var.nginx_ingress_namespace
  ingress_class_name = var.nginx_ingress_class_name

  # NodePort configuration
  node_port_http  = var.nginx_ingress_node_port_http
  node_port_https = var.nginx_ingress_node_port_https

  # ALB integration
  alb_https_listener_arn     = module.alb[0].https_listener_arn
  alb_listener_rule_priority = var.nginx_ingress_alb_rule_priority
  alb_path_patterns          = var.nginx_ingress_alb_path_patterns
  autoscaling_group_name     = module.eks.node_group_autoscaling_group_name

  # Network
  vpc_id   = local.resolved_vpc_id
  vpc_cidr = local.resolved_vpc_cidr

  # Controller sizing
  replica_count              = var.nginx_ingress_replica_count
  controller_requests_cpu    = var.nginx_ingress_requests_cpu
  controller_requests_memory = var.nginx_ingress_requests_memory
  controller_limits_cpu      = var.nginx_ingress_limits_cpu
  controller_limits_memory   = var.nginx_ingress_limits_memory

  # Autoscaling (HPA)
  hpa_enabled       = var.nginx_ingress_hpa_enabled
  hpa_min_replicas  = var.nginx_ingress_hpa_min_replicas
  hpa_max_replicas  = var.nginx_ingress_hpa_max_replicas
  hpa_target_cpu    = var.nginx_ingress_hpa_target_cpu
  hpa_target_memory = var.nginx_ingress_hpa_target_memory

  tags = local.common_tags

  depends_on = [
    module.eks,
    module.alb,
    module.helm_addons
  ]
}

# =============================================================================
# Prisma Cloud Defender Module
# =============================================================================
# Deploys Prisma Cloud Defender (Twistlock) as a DaemonSet for runtime security,
# vulnerability scanning, and compliance monitoring.
# Credentials are provided via GitHub Secrets (PRISMA_DEFENDER_*).
# =============================================================================
module "prisma" {
  count  = var.enable_prisma_defender ? 1 : 0
  source = "./modules/prisma"

  enable_prisma_defender = var.enable_prisma_defender
  namespace              = "twistlock"
  create_namespace       = true

  # Credentials from GitHub Secrets (via TF_VAR_ environment variables)
  service_parameter        = var.prisma_defender_service_parameter
  defender_ca_pem          = var.prisma_defender_ca_pem
  defender_client_cert_pem = var.prisma_defender_client_cert_pem
  defender_client_key_pem  = var.prisma_defender_client_key_pem
  admission_cert_pem       = var.prisma_defender_admission_cert_pem
  admission_key_pem        = var.prisma_defender_admission_key_pem
  install_bundle           = var.prisma_defender_install_bundle

  depends_on = [module.eks]
}

# =============================================================================
# Dynatrace Operator Module
# =============================================================================
# Deploys Dynatrace Operator and DynKube CR for full-stack EKS observability.
# Credentials are provided via GitHub Secrets (DYNATRACE_API_TOKEN,
# DYNATRACE_DATA_INGEST_TOKEN).
# =============================================================================
module "dynatrace" {
  count  = var.enable_dynatrace ? 1 : 0
  source = "./modules/dynatrace"

  enable_dynakube             = var.enable_dynakube
  dynakube_name               = "${var.environment_name}-${lower(var.client_id)}-eks"
  dynatrace_api_url           = var.dynatrace_api_url
  dynatrace_api_token         = var.dynatrace_api_token
  dynatrace_data_ingest_token = var.dynatrace_data_ingest_token
  operator_chart_version      = var.dynatrace_operator_chart_version

  # ActiveGate
  activegate_resources = var.dynatrace_activegate_resources
  activegate_replicas  = var.dynatrace_activegate_replicas

  # Telemetry Ingest
  enable_telemetry_ingest    = var.dynatrace_enable_telemetry_ingest
  telemetry_ingest_protocols = var.dynatrace_telemetry_ingest_protocols

  # OTel Collector
  enable_otel_collector = var.dynatrace_enable_otel_collector
  otel_collector_image  = var.dynatrace_otel_collector_image

  # Log Monitoring
  enable_log_monitoring = var.dynatrace_enable_log_monitoring
  log_monitoring_image  = var.dynatrace_log_monitoring_image

  # Namespace Injection (Opt-Out)
  dynatrace_injection_excluded_namespaces = var.dynatrace_injection_excluded_namespaces

  # Environment tagging
  environment_name = var.environment_name

  depends_on = [module.eks]
}

# =============================================================================
# Dynatrace RUM Agent - ALB Listener Rules
# =============================================================================
# Routes Dynatrace RUM JS agent requests (/ruxitagentjs_*, /rb_*) to the
# correct application path based on the Referer header.
# Uses 302 redirect (compatible with AWS provider ~> 5.0).
# =============================================================================
resource "aws_lb_listener_rule" "dynatrace_rum_marketplace" {
  count        = var.enable_dynatrace && var.alb_enable && var.nginx_ingress_enable ? 1 : 0
  listener_arn = module.alb[0].https_listener_arn
  priority     = 210

  action {
    type = "redirect"
    redirect {
      path        = "/riai/marketplace-ui/#{path}"
      status_code = "HTTP_302"
    }
  }

  condition {
    path_pattern {
      values = ["/ruxitagentjs_*", "/rb_*"]
    }
  }

  condition {
    http_header {
      http_header_name = "Referer"
      values           = ["*marketplace-ui*"]
    }
  }

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-dt-rum-marketplace"
  })
}

resource "aws_lb_listener_rule" "dynatrace_rum_canvas" {
  count        = var.enable_dynatrace && var.alb_enable && var.nginx_ingress_enable ? 1 : 0
  listener_arn = module.alb[0].https_listener_arn
  priority     = 211

  action {
    type = "redirect"
    redirect {
      path        = "/riai/canvas-web/#{path}"
      status_code = "HTTP_302"
    }
  }

  condition {
    path_pattern {
      values = ["/ruxitagentjs_*", "/rb_*"]
    }
  }

  condition {
    http_header {
      http_header_name = "Referer"
      values           = ["*canvas-web*"]
    }
  }

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-dt-rum-canvas"
  })
}

# =============================================================================
# Dynatrace S3 Log Forwarder
# =============================================================================
# Forwards ALB access logs from S3 to Dynatrace for analysis.
# Requires: ALB access logs enabled + forwarder container image in ECR.
# =============================================================================

# Enable EventBridge notifications on the ALB logs bucket
resource "aws_s3_bucket_notification" "alb_logs_eventbridge" {
  count  = var.alb_enable && var.alb_enable_access_logs && var.enable_dynatrace_s3_log_forwarder ? 1 : 0
  bucket = aws_s3_bucket.alb_logs[0].id

  eventbridge = true
}

module "dynatrace_s3_log_forwarder" {
  count  = var.alb_enable && var.alb_enable_access_logs && var.enable_dynatrace_s3_log_forwarder ? 1 : 0
  source = "./modules/dynatrace/s3-log-forwarder"

  environment_name           = var.environment_name
  client_id                  = var.client_id
  alb_logs_bucket_name       = aws_s3_bucket.alb_logs[0].id
  alb_logs_bucket_arn        = aws_s3_bucket.alb_logs[0].arn
  dynatrace_api_url          = var.dynatrace_api_url
  dynatrace_log_ingest_token = var.dynatrace_data_ingest_token
  forwarder_image_tag        = var.dynatrace_s3_forwarder_image_tag
  memory_size                = var.dynatrace_s3_forwarder_memory_size
  max_concurrency            = var.dynatrace_s3_forwarder_max_concurrency
  tags                       = local.common_tags

  depends_on = [aws_s3_bucket.alb_logs, aws_s3_bucket_notification.alb_logs_eventbridge]
}
