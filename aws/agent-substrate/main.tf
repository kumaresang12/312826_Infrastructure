# =============================================================================
# Agent Substrate — Terraform Root
# =============================================================================
# Provisions the EKS namespace, shared secret, and Fargate profile for
# on-demand Canvas agent pods on a dedicated agent cluster.
#
# Calling model:
#   - agent_environment  → the GitHub Environment for the agent cluster
#                          (drives OIDC auth, AWS account, kubectl provider)
#   - canvas_environment → the Canvas primary environment (e.g. devops12)
#                          (drives SSM prefix for credential reads and
#                           namespace/resource naming)
#
# This separation allows a single agent cluster to host substrates for
# multiple Canvas environments, each with their own namespace and secrets.
# All environments are assumed to be in the same AWS account.
#
# Run once per canvas_environment + trust_level combination.
# Re-run to rotate secrets.
# =============================================================================

locals {
  # SSM prefix for the agent cluster itself (cluster name lookup)
  agent_ssm_prefix = "/${var.agent_environment}/riai"

  # SSM prefix for the Canvas primary environment (credential reads)
  canvas_ssm_prefix = "/${var.canvas_environment}/riai"

  common_tags = {
    Environment = var.canvas_environment
    AgentCluster = var.agent_environment
    TrustLevel  = var.trust_level
    ManagedBy   = var.managed_by
    ClientId    = var.client_id
    Product     = var.product
    Owner       = var.owner
  }
}

# -----------------------------------------------------------------------------
# Providers
# -----------------------------------------------------------------------------

provider "aws" {
  region = var.aws_region
}

# Resolve agent cluster name from SSM (written by the foundation/EKS pipeline)
data "aws_ssm_parameter" "agent_cluster_name" {
  name = "${local.agent_ssm_prefix}/eks/cluster_name"
}

data "aws_eks_cluster" "agent" {
  name = data.aws_ssm_parameter.agent_cluster_name.value
}

data "aws_eks_cluster_auth" "agent" {
  name = data.aws_ssm_parameter.agent_cluster_name.value
}

provider "kubectl" {
  host                   = data.aws_eks_cluster.agent.endpoint
  cluster_ca_certificate = base64decode(data.aws_eks_cluster.agent.certificate_authority[0].data)
  token                  = data.aws_eks_cluster_auth.agent.token
  load_config_file       = false
}

# -----------------------------------------------------------------------------
# Agent Substrate Module
# -----------------------------------------------------------------------------

module "agent_substrate" {
  source = "./modules/agent-substrate"

  environment_name       = var.canvas_environment
  agent_cluster_name     = data.aws_ssm_parameter.agent_cluster_name.value
  trust_level            = var.trust_level
  enable_agent_tavily    = var.enable_agent_tavily
  agent_parallel_api_key = var.agent_parallel_api_key
  ssm_prefix             = local.canvas_ssm_prefix
  tags                   = local.common_tags
}
