# =============================================================================
# Canvas Agent Substrate — EKS Namespace + Shared Secret + Fargate Profile
# =============================================================================
# This is to support the concept of separate clusters for the canvas agents.
# The default is to use the primary cluster for the environment.
#
# Pre-provisions the runtime substrate for on-demand agent pods deployed via
# deploy-agent-to-eks.yml. The substrate is environment and tier specific but
# may target any cluster.
#
# The targeted EKS cluster defaults to the '{env}-riai-eks' cluster, but can
# be any cluster.
#
# Creates one namespace + secret + Fargate profile per run, identified by
# var.trust_level:
#   sandbox    -> {env}-canvas-agents-sandbox
#   production -> {env}-canvas-agents-production
#
# Run once per tier per environment. Re-run to rotate secrets.
#
# Secret sources:
#   - LiteLLM API key, Keycloak client secret — read from SSM
#   - Tavily API key — read from SSM when enable_agent_tavily = true
#   - Parallel AI API key — passed as a variable (GitHub Secret source)
# =============================================================================

locals {
  agent_namespace = "${var.environment_name}-canvas-agents-${var.trust_level}"
}

# -----------------------------------------------------------------------------
# SSM inputs — shared infrastructure credentials
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "agent_llm_proxy_api_key" {
  # TODO: use a trust_level-differentiated key — sandbox should reference a restricted-model key,
  # production the full-access key. Requires separate LiteLLM virtual keys to be generated via
  # the LiteLLM UI and stored in SSM before this can be parameterised.
  name = "${var.ssm_prefix}/litellm/keys/key-canvas-tenant1"
}

data "aws_ssm_parameter" "agent_llm_proxy_url" {
  name = "${var.ssm_prefix}/litellm/external_url"
}

data "aws_ssm_parameter" "agent_keycloak_client_secret" {
  name = "${var.ssm_prefix}/canvas/keycloak/backend_client_secret"
}

data "aws_ssm_parameter" "agent_tavily_api_key" {
  count = var.enable_agent_tavily ? 1 : 0
  name  = "${var.ssm_prefix}/canvas/web_search/tavily_api_key"
}

# -----------------------------------------------------------------------------
# Namespace
# -----------------------------------------------------------------------------
resource "kubectl_manifest" "agent_namespace" {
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
        trust-level: ${var.trust_level}
  YAML
}

# -----------------------------------------------------------------------------
# Shared secret — mounted by every agent pod via envFrom
# -----------------------------------------------------------------------------
resource "kubectl_manifest" "agent_secret" {
  yaml_body = templatefile("${path.module}/config/agent-secrets.yaml", {
    namespace              = local.agent_namespace
    llm_proxy_api_key      = base64encode(data.aws_ssm_parameter.agent_llm_proxy_api_key.value)
    llm_proxy_url          = base64encode(data.aws_ssm_parameter.agent_llm_proxy_url.value)
    keycloak_client_secret = base64encode(data.aws_ssm_parameter.agent_keycloak_client_secret.value)
    tavily_api_key         = base64encode(var.enable_agent_tavily ? data.aws_ssm_parameter.agent_tavily_api_key[0].value : "")
    parallel_api_key       = base64encode(var.agent_parallel_api_key)
  })

  depends_on = [kubectl_manifest.agent_namespace]
}

# -----------------------------------------------------------------------------
# Fargate pod execution role
# -----------------------------------------------------------------------------
resource "aws_iam_role" "agent_fargate_pod_execution" {
  name = "canvas-agent-fargate-${var.environment_name}-${var.trust_level}"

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
    TrustLevel  = var.trust_level
  })
}

resource "aws_iam_role_policy_attachment" "agent_fargate_pod_execution" {
  role       = aws_iam_role.agent_fargate_pod_execution.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSFargatePodExecutionRolePolicy"
}

# -----------------------------------------------------------------------------
# Fargate profile — schedules agent pods onto Fargate in the agent namespace
# -----------------------------------------------------------------------------
resource "aws_eks_fargate_profile" "agent" {
  cluster_name           = var.agent_cluster_name
  fargate_profile_name   = "canvas-agents-${var.environment_name}-${var.trust_level}"
  pod_execution_role_arn = aws_iam_role.agent_fargate_pod_execution.arn

  selector {
    namespace = local.agent_namespace
  }

  tags = merge(var.tags, {
    Application = "canvas"
    Subsystem   = "canvas-agent-substrate"
    TrustLevel  = var.trust_level
  })

  depends_on = [aws_iam_role_policy_attachment.agent_fargate_pod_execution]
}

# -----------------------------------------------------------------------------
# SSM outputs — consumed by deploy-agent-to-eks.yml
# -----------------------------------------------------------------------------
data "aws_caller_identity" "current" {}

resource "aws_ssm_parameter" "agent_namespace" {
  name        = "${var.ssm_prefix}/canvas/agent-substrate/namespace-${var.trust_level}"
  type        = "String"
  value       = local.agent_namespace
  description = "Kubernetes ${var.trust_level} namespace for agent pods (deploy-agent-to-eks.yml)"
  overwrite   = true

  tags = merge(var.tags, {
    Application = "canvas"
    Subsystem   = "canvas-agent-substrate"
    TrustLevel  = var.trust_level
  })
}

resource "aws_ssm_parameter" "agent_cluster_name" {
  name        = "${var.ssm_prefix}/canvas/agent-substrate/${var.trust_level}/eks/cluster_name"
  type        = "String"
  value       = var.agent_cluster_name
  description = "EKS cluster hosting the ${var.trust_level} agent namespace (deploy-agent-to-eks.yml)"
  overwrite   = true

  tags = merge(var.tags, {
    Application = "canvas"
    Subsystem   = "canvas-agent-substrate"
    TrustLevel  = var.trust_level
  })
}

resource "aws_ssm_parameter" "agent_cluster_account_id" {
  name        = "${var.ssm_prefix}/canvas/agent-substrate/${var.trust_level}/ecr/account_id"
  type        = "String"
  value       = data.aws_caller_identity.current.account_id
  description = "AWS account ID hosting the ${var.trust_level} agent cluster ECR (deploy-agent-to-eks.yml)"
  overwrite   = true

  tags = merge(var.tags, {
    Application = "canvas"
    Subsystem   = "canvas-agent-substrate"
    TrustLevel  = var.trust_level
  })
}
