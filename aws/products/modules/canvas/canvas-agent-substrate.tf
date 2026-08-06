# =============================================================================
# Canvas Agent Substrate — EKS Namespace + Shared Secret + Fargate Profile
# =============================================================================
# Pre-provisions the runtime substrate for on-demand agent pods deployed via
# deploy-agent-to-eks.yml.
#
# Creates one namespace + secret + Fargate profile per run, identified by
# var.agent_tier:
#   sandbox    -> {env}-canvas-agents-sandbox
#   production -> {env}-canvas-agents-production
#
# Run once per tier per environment. Re-run to rotate secrets.
#
# Gated by var.enable_agent_substrate. Defaults to false.
#
# Secret sources:
#   - LiteLLM API key, Keycloak client secret — read from SSM
#   - Tavily API key — read from SSM when enable_agent_tavily = true
#   - Parallel AI API key — passed as a variable (GitHub Secret source)
# =============================================================================

locals {
  agent_namespace = "${var.environment_name}-canvas-agents-${var.agent_tier}"
}

# -----------------------------------------------------------------------------
# SSM inputs — shared infrastructure credentials
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "agent_llm_proxy_api_key" {
  count = var.enable_agent_substrate ? 1 : 0
  name  = "${local.ssm_prefix}/litellm/keys/key-canvas-tenant1"
}

data "aws_ssm_parameter" "agent_llm_proxy_url" {
  count = var.enable_agent_substrate ? 1 : 0
  name  = "${local.ssm_prefix}/litellm/external_url"
}

data "aws_ssm_parameter" "agent_keycloak_client_secret" {
  count = var.enable_agent_substrate ? 1 : 0
  name  = "${local.ssm_prefix}/canvas/keycloak/backend_client_secret"
}

data "aws_ssm_parameter" "agent_tavily_api_key" {
  count = var.enable_agent_substrate && var.enable_agent_tavily ? 1 : 0
  name  = "${local.ssm_prefix}/canvas/web_search/tavily_api_key"
}

# -----------------------------------------------------------------------------
# Namespace
# -----------------------------------------------------------------------------
resource "kubectl_manifest" "agent_namespace" {
  count = var.enable_agent_substrate ? 1 : 0

  yaml_body = <<-YAML
    apiVersion: v1
    kind: Namespace
    metadata:
      name: ${local.agent_namespace}
      labels:
        app.kubernetes.io/managed-by: terraform
        app: canvas
        component: canvas-agent-substrate
        environment: ${var.environment_name}
        agent-tier: ${var.agent_tier}
  YAML
}

# -----------------------------------------------------------------------------
# Shared secret — mounted by every agent pod via envFrom
# -----------------------------------------------------------------------------
resource "kubectl_manifest" "agent_secret" {
  count = var.enable_agent_substrate ? 1 : 0

  yaml_body = templatefile("${path.module}/canvas-config/agent-secrets.yaml", {
    namespace              = local.agent_namespace
    llm_proxy_api_key      = base64encode(data.aws_ssm_parameter.agent_llm_proxy_api_key[0].value)
    llm_proxy_url          = base64encode(data.aws_ssm_parameter.agent_llm_proxy_url[0].value)
    keycloak_client_secret = base64encode(data.aws_ssm_parameter.agent_keycloak_client_secret[0].value)
    tavily_api_key         = base64encode(var.enable_agent_tavily ? data.aws_ssm_parameter.agent_tavily_api_key[0].value : "")
    parallel_api_key       = base64encode(var.agent_parallel_api_key)
  })

  depends_on = [kubectl_manifest.agent_namespace]
}

# -----------------------------------------------------------------------------
# Fargate pod execution role
# -----------------------------------------------------------------------------
resource "aws_iam_role" "agent_fargate_pod_execution" {
  count = var.enable_agent_substrate ? 1 : 0

  name = "canvas-agent-fargate-${var.environment_name}-${var.agent_tier}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "eks-fargate-pods.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = merge(var.tags, {
    Application = "canvas"
    Subsystem   = "canvas-agent-substrate"
    AgentTier   = var.agent_tier
  })
}

resource "aws_iam_role_policy_attachment" "agent_fargate_pod_execution" {
  count = var.enable_agent_substrate ? 1 : 0

  role       = aws_iam_role.agent_fargate_pod_execution[0].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSFargatePodExecutionRolePolicy"
}

# -----------------------------------------------------------------------------
# Fargate profile — schedules agent pods onto Fargate in the agent namespace
# -----------------------------------------------------------------------------
resource "aws_eks_fargate_profile" "agent" {
  count = var.enable_agent_substrate ? 1 : 0

  cluster_name           = var.agent_cluster_name
  fargate_profile_name   = "canvas-agents-${var.environment_name}-${var.agent_tier}"
  pod_execution_role_arn = aws_iam_role.agent_fargate_pod_execution[0].arn

  selector {
    namespace = local.agent_namespace
  }

  tags = merge(var.tags, {
    Application = "canvas"
    Subsystem   = "canvas-agent-substrate"
    AgentTier   = var.agent_tier
  })

  depends_on = [aws_iam_role_policy_attachment.agent_fargate_pod_execution]
}

# -----------------------------------------------------------------------------
# SSM outputs — namespace and cluster name for the deploy pipeline to reference
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "agent_namespace" {
  count = var.enable_agent_substrate ? 1 : 0

  name        = "${local.ssm_prefix}/canvas/agent-substrate/namespace-${var.agent_tier}"
  type        = "String"
  value       = local.agent_namespace
  description = "Kubernetes ${var.agent_tier} namespace for agent pods (deploy-agent-to-eks.yml)"
  overwrite   = true

  tags = merge(var.tags, {
    Application = "canvas"
    Subsystem   = "canvas-agent-substrate"
    AgentTier   = var.agent_tier
  })
}

resource "aws_ssm_parameter" "agent_cluster_name" {
  count = var.enable_agent_substrate ? 1 : 0

  name        = "${local.ssm_prefix}/canvas/agent-substrate/${var.agent_tier}/eks/cluster_name"
  type        = "String"
  value       = var.agent_cluster_name
  description = "EKS cluster hosting the ${var.agent_tier} agent namespace (deploy-agent-to-eks.yml)"
  overwrite   = true

  tags = merge(var.tags, {
    Application = "canvas"
    Subsystem   = "canvas-agent-substrate"
    AgentTier   = var.agent_tier
  })
}

data "aws_caller_identity" "current" {}

resource "aws_ssm_parameter" "agent_cluster_account_id" {
  count = var.enable_agent_substrate ? 1 : 0

  name        = "${local.ssm_prefix}/canvas/agent-substrate/${var.agent_tier}/ecr/account_id"
  type        = "String"
  value       = data.aws_caller_identity.current.account_id
  description = "AWS account ID hosting the ${var.agent_tier} agent cluster ECR (deploy-agent-to-eks.yml)"
  overwrite   = true

  tags = merge(var.tags, {
    Application = "canvas"
    Subsystem   = "canvas-agent-substrate"
    AgentTier   = var.agent_tier
  })
}
