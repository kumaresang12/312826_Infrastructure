# =============================================================================
# Products Module - Provider Configuration
# =============================================================================
# This module manages application products (marketplace, etc.) deployed to the
# RIAI platform. Each product is a submodule that can be enabled/disabled via
# feature flags.
# =============================================================================

provider "aws" {
  region = var.aws_region

  ignore_tags {
    keys = ["EnvironmentType"]
  }
}

# Configure Keycloak provider for client management
# Uses the admin credentials from SSM (stored by Keycloak pipeline)
provider "keycloak" {
  client_id = "admin-cli"
  username  = local.keycloak_admin_user
  password  = local.keycloak_admin_password
  url       = local.keycloak_external_url
}

# Connect to EKS cluster for Kubernetes resources (Canvas DB init)
data "aws_eks_cluster" "cluster" {
  name = local.eks_cluster_name
}

data "aws_eks_cluster_auth" "cluster" {
  name = local.eks_cluster_name
}

provider "kubernetes" {
  host                   = data.aws_eks_cluster.cluster.endpoint
  cluster_ca_certificate = base64decode(data.aws_eks_cluster.cluster.certificate_authority[0].data)
  token                  = data.aws_eks_cluster_auth.cluster.token
}

provider "kubectl" {
  host                   = data.aws_eks_cluster.cluster.endpoint
  cluster_ca_certificate = base64decode(data.aws_eks_cluster.cluster.certificate_authority[0].data)
  token                  = data.aws_eks_cluster_auth.cluster.token
  load_config_file       = false
}

# Get current AWS account ID and region
data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

# =============================================================================
# Product Submodules - Conditionally enabled via feature flags
# =============================================================================

module "marketplace" {
  source = "./modules/marketplace"
  count  = var.enable_marketplace ? 1 : 0

  # Common configuration
  environment_name = var.environment_name
  environment_type = var.environment_type
  aws_region       = var.aws_region

  # Keycloak configuration (passed from parent)
  keycloak_realm_name                     = local.keycloak_realm_name
  keycloak_external_url                   = local.keycloak_external_url
  keycloak_name_prefix                    = var.keycloak_name_prefix
  keycloak_name_env_code                  = var.keycloak_name_env_code
  oidc_identity_provider_alias            = var.oidc_identity_provider_alias
  oidc_identity_provider_mapper_sync_mode = var.oidc_identity_provider_mapper_sync_mode
  enable_oidc_role_mappers                = local.keycloak_enable_oidc_mappers
  keycloak_default_group_mode             = var.keycloak_default_group_mode
  enable_granular_env_access              = var.enable_granular_env_access

  # URL configuration
  domain_name          = var.domain_name
  marketplace_path     = var.marketplace_path
  environment_base_url = local.environment_base_url

  # ALB configuration (for .well-known listener rule)
  alb_https_listener_arn         = local.alb_https_listener_arn
  nginx_ingress_target_group_arn = local.nginx_ingress_target_group_arn
  name_prefix                    = "${var.environment_name}-riai"

  # CDN custom domain
  marketplace_cdn_acm_certificate_arn = var.marketplace_cdn_acm_certificate_arn
  marketplace_cdn_custom_domain = (
    local.resolved_domain_name != ""
    ? "${local.subdomain_name}-marketplace-cdn.${local.resolved_domain_name}"
    : ""
  )

  # Tags
  tags = local.common_tags
}

# =============================================================================
# Canvas Module
# =============================================================================

module "canvas" {
  source = "./modules/canvas"
  count  = var.enable_canvas ? 1 : 0

  # Common configuration
  environment_name = var.environment_name
  environment_type = var.environment_type
  aws_region       = var.aws_region

  # Keycloak configuration (passed from parent)
  keycloak_realm_name                     = local.keycloak_realm_name
  keycloak_external_url                   = local.keycloak_external_url
  keycloak_name_prefix                    = var.keycloak_name_prefix
  keycloak_name_env_code                  = var.keycloak_name_env_code
  oidc_identity_provider_alias            = var.oidc_identity_provider_alias
  oidc_identity_provider_mapper_sync_mode = var.oidc_identity_provider_mapper_sync_mode
  enable_oidc_role_mappers                = local.keycloak_enable_oidc_mappers
  keycloak_default_group_mode             = var.keycloak_default_group_mode
  enable_granular_env_access              = var.enable_granular_env_access
  pkce_code_challenge_method              = local.keycloak_pkce_enabled_for_apps ? "S256" : ""

  # URL configuration
  domain_name          = var.domain_name
  canvas_path          = var.canvas_path
  environment_base_url = local.environment_base_url

  # IRSA configuration
  enable_irsa                 = var.canvas_enable_irsa
  canvas_namespace            = var.canvas_namespace
  canvas_service_account_name = var.canvas_service_account_name

  # Codegen-apps (ECS Fargate substrate for user-provided apps)
  enable_codegen_apps = var.enable_codegen_apps
  codegen_apps_base_domain = (
    var.codegen_apps_base_domain != ""
    ? var.codegen_apps_base_domain
    : (local.resolved_domain_name != "" ? "${local.subdomain_name}-codegen-apps.${local.resolved_domain_name}" : "")
  )
  codegen_apps_acm_certificate_arn     = var.codegen_apps_acm_certificate_arn
  codegen_apps_alb_ingress_cidr_blocks = var.codegen_apps_alb_ingress_cidr_blocks
  codegen_apps_log_retention_days      = var.codegen_apps_log_retention_days
  codegen_apps_enable_fargate_spot     = var.codegen_apps_enable_fargate_spot
  codegen_apps_container_insights      = var.codegen_apps_container_insights

  # Canvas Module Aurora Database Configuration
  canvas_db_namespace = var.canvas_db_namespace
  canvas_databases    = var.canvas_databases

  # Canvas Module Aurora/PostgreSQL Configuration
  aurora_endpoint           = local.aurora_endpoint
  postgresql_admin_user     = var.postgresql_admin_user
  postgresql_admin_password = var.postgresql_admin_password
  postgresql_port           = var.postgresql_port
  postgresql_ssl_mode       = var.postgresql_ssl_mode

  # Canvas Module Aurora Database Init Job Configuration
  db_init_image           = var.db_init_image
  db_init_job_ttl_seconds = var.db_init_job_ttl_seconds

  # Tags
  tags = local.common_tags
}

# =============================================================================
# Canvas IDE Module
# =============================================================================

module "canvas_ide" {
  source = "./modules/canvas-ide"
  count  = var.enable_canvas_ide ? 1 : 0

  environment_name = var.environment_name
  environment_type = var.environment_type
  aws_region       = var.aws_region

  canvas_ide_namespace            = var.canvas_ide_namespace
  canvas_ide_service_account_name = var.canvas_ide_service_account_name

  tags = local.common_tags
}

# =============================================================================
# Control Tower Module
# =============================================================================

module "control_tower" {
  source = "./modules/control-tower"
  count  = var.enable_control_tower ? 1 : 0

  # Common configuration
  environment_name = var.environment_name
  environment_type = var.environment_type
  aws_region       = var.aws_region

  # Keycloak configuration (passed from parent)
  keycloak_realm_name                     = local.keycloak_realm_name
  keycloak_external_url                   = local.keycloak_external_url
  keycloak_name_prefix                    = var.keycloak_name_prefix
  keycloak_name_env_code                  = var.keycloak_name_env_code
  oidc_identity_provider_alias            = var.oidc_identity_provider_alias
  oidc_identity_provider_mapper_sync_mode = var.oidc_identity_provider_mapper_sync_mode
  enable_oidc_role_mappers                = local.keycloak_enable_oidc_mappers
  keycloak_default_group_mode             = var.keycloak_default_group_mode
  enable_granular_env_access              = var.enable_granular_env_access

  # URL configuration
  domain_name          = var.domain_name
  control_tower_path   = var.control_tower_path
  environment_base_url = local.environment_base_url

  # Kubernetes namespace
  controltower_namespace = var.controltower_namespace

  # Control Tower Module Aurora Database Configuration
  controltower_db_namespace = var.controltower_db_namespace
  controltower_databases    = var.controltower_databases

  # Control Tower Module Aurora/PostgreSQL Configuration
  aurora_endpoint           = local.aurora_endpoint
  postgresql_admin_user     = var.postgresql_admin_user
  postgresql_admin_password = var.postgresql_admin_password
  postgresql_port           = var.postgresql_port
  postgresql_ssl_mode       = var.postgresql_ssl_mode

  # Control Tower Module Aurora Database Init Job Configuration
  db_init_image           = var.db_init_image
  db_init_job_ttl_seconds = var.db_init_job_ttl_seconds

  # Tags
  tags = local.common_tags
}

# =============================================================================
# Enterprise Memory Module
# =============================================================================

# Import existing Neptune Private Graph Endpoint (created manually via AWS Console)
module "enterprise_memory" {
  source = "./modules/enterprise-memory"
  count  = var.enable_enterprise_memory ? 1 : 0

  # Common configuration
  environment_name = var.environment_name
  environment_type = var.environment_type
  aws_region       = var.aws_region

  # Keycloak configuration (passed from parent)
  keycloak_realm_name                     = local.keycloak_realm_name
  keycloak_external_url                   = local.keycloak_external_url
  keycloak_name_prefix                    = var.keycloak_name_prefix
  keycloak_name_env_code                  = var.keycloak_name_env_code
  oidc_identity_provider_alias            = var.oidc_identity_provider_alias
  oidc_identity_provider_mapper_sync_mode = var.oidc_identity_provider_mapper_sync_mode
  enable_oidc_role_mappers                = local.keycloak_enable_oidc_mappers
  keycloak_default_group_mode             = var.keycloak_default_group_mode
  enable_granular_env_access              = var.enable_granular_env_access

  # URL configuration
  domain_name            = var.domain_name
  enterprise_memory_path = var.enterprise_memory_path
  environment_base_url   = local.environment_base_url

  # Kubernetes namespace
  enterprisememory_namespace = var.enterprisememory_namespace


  # Enterprise Memory Module Aurora Database Configuration
  enterprisememory_db_namespace = var.enterprisememory_db_namespace
  enterprisememory_databases    = var.enterprisememory_databases

  # Enterprise Memory Module Aurora/PostgreSQL Configuration
  aurora_endpoint           = local.aurora_endpoint
  postgresql_admin_user     = var.postgresql_admin_user
  postgresql_admin_password = var.postgresql_admin_password
  postgresql_port           = var.postgresql_port
  postgresql_ssl_mode       = var.postgresql_ssl_mode

  # Enterprise Memory Module Aurora Database Init Job Configuration
  db_init_image           = var.db_init_image
  db_init_job_ttl_seconds = var.db_init_job_ttl_seconds

  # VPC and EKS Configuration for Neptune Analytics
  vpc_id                         = local.vpc_id
  private_subnet_ids             = local.private_subnet_ids
  eks_cluster_security_group_id  = local.eks_cluster_security_group_id
  neptune_endpoint_recreate_date = var.neptune_endpoint_recreate_date

  # Tags
  tags = local.common_tags
}

# =============================================================================
# Tools Module
# =============================================================================

module "tools" {
  source = "./modules/tools"
  count  = var.enable_tools ? 1 : 0

  # Common configuration
  environment_name = var.environment_name
  environment_type = var.environment_type
  aws_region       = var.aws_region
  enable_tools     = true

  # Keycloak configuration (passed from parent)
  keycloak_realm_name                     = local.keycloak_realm_name
  keycloak_external_url                   = local.keycloak_external_url
  keycloak_name_prefix                    = var.keycloak_name_prefix
  keycloak_name_env_code                  = var.keycloak_name_env_code
  oidc_identity_provider_alias            = var.oidc_identity_provider_alias
  oidc_identity_provider_mapper_sync_mode = var.oidc_identity_provider_mapper_sync_mode
  enable_oidc_role_mappers                = local.keycloak_enable_oidc_mappers
  keycloak_default_group_mode             = var.keycloak_default_group_mode
  enable_granular_env_access              = var.enable_granular_env_access

  # URL configuration
  domain_name          = var.domain_name
  tools_path           = var.tools_path
  environment_base_url = local.environment_base_url

  # Kubernetes namespace
  tools_namespace = var.tools_namespace

  # Tools Module Aurora Database Configuration
  tools_db_namespace = var.tools_db_namespace
  tools_databases    = var.tools_databases

  # Tools Module Aurora/PostgreSQL Configuration
  aurora_endpoint           = local.aurora_endpoint
  postgresql_admin_user     = var.postgresql_admin_user
  postgresql_admin_password = var.postgresql_admin_password
  postgresql_port           = var.postgresql_port
  postgresql_ssl_mode       = var.postgresql_ssl_mode

  # Tools Module Aurora Database Init Job Configuration
  db_init_image           = var.db_init_image
  db_init_job_ttl_seconds = var.db_init_job_ttl_seconds

  # Tags
  tags = local.common_tags
}

# =============================================================================
# Integration Hub Module
# =============================================================================

module "integration_hub" {
  source = "./modules/integration-hub"
  count  = var.enable_integration_hub ? 1 : 0

  # Common configuration
  environment_name = var.environment_name
  environment_type = var.environment_type
  aws_region       = var.aws_region

  # Keycloak configuration (passed from parent)
  keycloak_realm_name                     = local.keycloak_realm_name
  keycloak_external_url                   = local.keycloak_external_url
  keycloak_name_prefix                    = var.keycloak_name_prefix
  keycloak_name_env_code                  = var.keycloak_name_env_code
  oidc_identity_provider_alias            = var.oidc_identity_provider_alias
  oidc_identity_provider_mapper_sync_mode = var.oidc_identity_provider_mapper_sync_mode
  enable_oidc_role_mappers                = local.keycloak_enable_oidc_mappers
  keycloak_default_group_mode             = var.keycloak_default_group_mode
  enable_granular_env_access              = var.enable_granular_env_access

  # URL configuration
  domain_name          = var.domain_name
  integration_hub_path = var.integration_hub_path
  environment_base_url = local.environment_base_url

  # IH-Agents (ECS Fargate substrate for Integration Hub agents)
  ih_agents_base_domain = (
    var.ih_agents_base_domain != ""
    ? var.ih_agents_base_domain
    : (local.resolved_domain_name != "" ? "${local.subdomain_name}-ih-agents.${local.resolved_domain_name}" : "")
  )
  ih_agents_acm_certificate_arn = var.ih_agents_acm_certificate_arn

  # Kubernetes namespace
  integration_hub_namespace = var.integration_hub_namespace

  # Integration Hub Module Aurora Database Configuration
  integration_hub_db_namespace = var.integration_hub_db_namespace
  integrationhub_databases     = var.integrationhub_databases

  # Integration Hub Module Aurora/PostgreSQL Configuration
  aurora_endpoint           = local.aurora_endpoint
  postgresql_admin_user     = var.postgresql_admin_user
  postgresql_admin_password = var.postgresql_admin_password
  postgresql_port           = var.postgresql_port
  postgresql_ssl_mode       = var.postgresql_ssl_mode

  # Integration Hub Module Aurora Database Init Job Configuration
  db_init_image           = var.db_init_image
  db_init_job_ttl_seconds = var.db_init_job_ttl_seconds

  # Tags
  tags = local.common_tags
}

# =============================================================================
# UMP Module
# =============================================================================

# =============================================================================
# IH-Agents EKS Module
# =============================================================================

module "ih_agents_eks" {
  source = "./modules/ih-agents-eks"
  count  = var.enable_ih_agents_eks ? 1 : 0

  environment_name = var.environment_name
  client_id        = var.client_id
  aws_region       = var.aws_region

  kubernetes_version              = var.ih_agents_eks_kubernetes_version
  instance_types                  = var.ih_agents_eks_instance_types
  ami_type                        = var.ih_agents_eks_ami_type
  capacity_type                   = var.ih_agents_eks_capacity_type
  desired_size                    = var.ih_agents_eks_desired_size
  max_size                        = var.ih_agents_eks_max_size
  min_size                        = var.ih_agents_eks_min_size
  disk_size                       = var.ih_agents_eks_disk_size
  enable_cloudwatch_observability = var.ih_agents_eks_enable_cloudwatch_observability
  addons_versions                 = var.ih_agents_eks_addons_versions

  tags = local.common_tags
}

module "ump" {
  source = "./modules/ump"
  count  = var.enable_ump ? 1 : 0

  # Common configuration
  environment_name = var.environment_name
  environment_type = var.environment_type
  aws_region       = var.aws_region

  # Keycloak configuration (passed from parent)
  keycloak_realm_name                     = local.keycloak_realm_name
  keycloak_external_url                   = local.keycloak_external_url
  keycloak_name_prefix                    = var.keycloak_name_prefix
  keycloak_name_env_code                  = var.keycloak_name_env_code
  oidc_identity_provider_alias            = var.oidc_identity_provider_alias
  oidc_identity_provider_mapper_sync_mode = var.oidc_identity_provider_mapper_sync_mode
  enable_oidc_role_mappers                = local.keycloak_enable_oidc_mappers
  keycloak_default_group_mode             = var.keycloak_default_group_mode
  enable_granular_env_access              = var.enable_granular_env_access

  # Canvas integration - only applies when both Canvas is enabled AND this is a UMP environment
  enable_canvas_integration      = var.enable_canvas && startswith(var.environment_name, "ump")
  canvas_web_manager_role_id     = var.enable_canvas && startswith(var.environment_name, "ump") ? module.canvas[0].canvas_web_manager_role_id : null
  canvas_web_viewer_role_id      = var.enable_canvas && startswith(var.environment_name, "ump") ? module.canvas[0].canvas_web_viewer_role_id : null
  canvas_backend_manager_role_id = var.enable_canvas && startswith(var.environment_name, "ump") ? module.canvas[0].canvas_backend_manager_role_id : null
  canvas_backend_viewer_role_id  = var.enable_canvas && startswith(var.environment_name, "ump") ? module.canvas[0].canvas_backend_viewer_role_id : null

  # URL configuration
  domain_name          = var.domain_name
  ump_path             = var.ump_path
  environment_base_url = local.environment_base_url

  # Tags
  tags = local.common_tags
}

# =============================================================================
# Talent Acquisition Module
# =============================================================================

module "talent_acquisition" {
  source = "./modules/talent-acquisition"
  count  = var.enable_talent_acquisition ? 1 : 0

  # Common configuration
  environment_name = var.environment_name
  environment_type = var.environment_type
  aws_region       = var.aws_region

  # Keycloak configuration (passed from parent)
  keycloak_realm_name                     = local.keycloak_realm_name
  keycloak_external_url                   = local.keycloak_external_url
  keycloak_name_prefix                    = var.keycloak_name_prefix
  keycloak_name_env_code                  = var.keycloak_name_env_code
  oidc_identity_provider_alias            = var.oidc_identity_provider_alias
  oidc_identity_provider_mapper_sync_mode = var.oidc_identity_provider_mapper_sync_mode
  enable_oidc_role_mappers                = local.keycloak_enable_oidc_mappers
  keycloak_default_group_mode             = var.keycloak_default_group_mode
  enable_granular_env_access              = var.enable_granular_env_access

  # Canvas integration - only applies when both Canvas is enabled AND this is a talent-acquisition environment
  enable_canvas_integration      = var.enable_canvas && startswith(var.environment_name, "talent-acquisition")
  canvas_web_manager_role_id     = var.enable_canvas && startswith(var.environment_name, "talent-acquisition") ? module.canvas[0].canvas_web_manager_role_id : null
  canvas_web_viewer_role_id      = var.enable_canvas && startswith(var.environment_name, "talent-acquisition") ? module.canvas[0].canvas_web_viewer_role_id : null
  canvas_backend_manager_role_id = var.enable_canvas && startswith(var.environment_name, "talent-acquisition") ? module.canvas[0].canvas_backend_manager_role_id : null
  canvas_backend_viewer_role_id  = var.enable_canvas && startswith(var.environment_name, "talent-acquisition") ? module.canvas[0].canvas_backend_viewer_role_id : null

  # IRSA configuration
  talent_acquisition_namespace            = var.talent_acquisition_namespace
  talent_acquisition_service_account_name = var.talent_acquisition_service_account_name

  # URL configuration
  domain_name               = var.domain_name
  talent_acquisition_path   = var.talent_acquisition_path
  environment_base_url      = local.environment_base_url

  # Talent Acquisition Module Aurora Database Configuration
  talent_acquisition_db_namespace = var.talent_acquisition_db_namespace
  talent_acquisition_databases    = var.talent_acquisition_databases
  
  # Talent Acquisition Module Aurora/PostgreSQL Configuration
  aurora_endpoint           = local.aurora_endpoint
  postgresql_admin_user     = var.postgresql_admin_user
  postgresql_admin_password = var.postgresql_admin_password
  postgresql_port           = var.postgresql_port
  postgresql_ssl_mode       = var.postgresql_ssl_mode

  # Talent Acquisition Module Aurora Database Init Job Configuration
  db_init_image           = var.db_init_image
  db_init_job_ttl_seconds = var.db_init_job_ttl_seconds

  # Tags
  tags = local.common_tags
}

# =============================================================================
# Control Plane Module
# =============================================================================

module "control_plane" {
  source = "./modules/control-plane"
  count  = var.enable_control_plane ? 1 : 0

  # Common configuration
  environment_name = var.environment_name
  environment_type = var.environment_type
  aws_region       = var.aws_region

  # Keycloak configuration (passed from parent)
  keycloak_realm_name                     = local.keycloak_realm_name
  keycloak_external_url                   = local.keycloak_external_url
  keycloak_name_prefix                    = var.keycloak_name_prefix
  keycloak_name_env_code                  = var.keycloak_name_env_code
  oidc_identity_provider_alias            = var.oidc_identity_provider_alias
  oidc_identity_provider_mapper_sync_mode = var.oidc_identity_provider_mapper_sync_mode
  enable_oidc_role_mappers                = local.keycloak_enable_oidc_mappers
  keycloak_default_group_mode             = var.keycloak_default_group_mode
  enable_granular_env_access              = var.enable_granular_env_access
  pkce_code_challenge_method              = local.keycloak_pkce_enabled_for_apps ? "S256" : ""

  # URL configuration
  domain_name                = var.domain_name
  control_plane_path         = var.control_plane_path
  control_plane_backend_path = var.control_plane_backend_path
  environment_base_url       = local.environment_base_url

  # Control Plane Module Aurora Database Configuration
  controlplane_db_namespace = var.controlplane_db_namespace
  controlplane_databases    = var.controlplane_databases

  # Control Plane Module Aurora/PostgreSQL Configuration
  aurora_endpoint           = local.aurora_endpoint
  postgresql_admin_user     = var.postgresql_admin_user
  postgresql_admin_password = var.postgresql_admin_password
  postgresql_port           = var.postgresql_port
  postgresql_ssl_mode       = var.postgresql_ssl_mode

  # Control Plane Module Aurora Database Init Job Configuration
  db_init_image           = var.db_init_image
  db_init_job_ttl_seconds = var.db_init_job_ttl_seconds

  # Tags
  tags = local.common_tags
}
