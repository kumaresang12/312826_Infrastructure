# =============================================================================
# Canvas Codegen-Agent Sandbox — EKS Namespace + Shared Secret
# =============================================================================
# Provisions the runtime substrate for on-demand agent pods deployed via the
# deploy-agent-to-eks.yml pipeline:
#
#   * Kubernetes namespace (default: "agents")
#   * Kubernetes Secret "agent-secrets" containing shared infrastructure
#     credentials (LiteLLM, Keycloak, web search keys). Pods mount this via
#     envFrom so secrets never pass through the deploy pipeline.
#
# Gated by var.enable_agent_sandbox_substrate. Defaults to false — must be
# explicitly enabled per environment.
#
# Target cluster:
#   Determined by local.agent_sandbox_eks_cluster_name (canvas-agent-sandbox-eks.tf).
#   When enable_agent_sandbox_eks = false (default), targets the primary cluster.
#   When enable_agent_sandbox_eks = true, targets the dedicated agent EKS cluster.
#
# Secret sources:
#   - LiteLLM API key, Keycloak client secret, Tavily API key — read from SSM
#     (same paths used by Canvas application via deploy/values.yaml)
#   - Parallel AI API key — passed as a variable (GitHub Secret source)
#
# The GitHub Actions deploy-agent-to-eks.yml pipeline assumes this secret
# exists before deploying any agent pod.
# =============================================================================

# -----------------------------------------------------------------------------
# SSM inputs — shared infrastructure credentials
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "agent_sandbox_llm_proxy_api_key" {
  count = var.enable_agent_sandbox_substrate ? 1 : 0
  name  = "${local.ssm_prefix}/litellm/keys/key-canvas-tenant1"
}

data "aws_ssm_parameter" "agent_sandbox_llm_proxy_url" {
  count = var.enable_agent_sandbox_substrate ? 1 : 0
  name  = "${local.ssm_prefix}/litellm/external_url"
}

data "aws_ssm_parameter" "agent_sandbox_keycloak_client_secret" {
  count = var.enable_agent_sandbox_substrate ? 1 : 0
  name  = "${local.ssm_prefix}/canvas/keycloak/backend_client_secret"
}

data "aws_ssm_parameter" "agent_sandbox_tavily_api_key" {
  count = var.enable_agent_sandbox_substrate && var.enable_agent_sandbox_tavily ? 1 : 0
  name  = "${local.ssm_prefix}/canvas/web_search/tavily_api_key"
}

# -----------------------------------------------------------------------------
# Namespace
# -----------------------------------------------------------------------------
locals {
  agent_sandbox_namespace = coalesce(var.agent_sandbox_namespace, "${var.environment_name}-canvas-agents")
}

resource "kubectl_manifest" "agent_sandbox_namespace" {
  count = var.enable_agent_sandbox_substrate ? 1 : 0

  yaml_body = <<-YAML
    apiVersion: v1
    kind: Namespace
    metadata:
      name: ${local.agent_sandbox_namespace}
      labels:
        app.kubernetes.io/managed-by: terraform
        app: canvas
        component: codegen-agent-sandbox
        environment: ${var.environment_name}
  YAML
}

# -----------------------------------------------------------------------------
# Shared secret — mounted by every agent pod via envFrom
# -----------------------------------------------------------------------------
resource "kubectl_manifest" "agent_sandbox_secret" {
  count = var.enable_agent_sandbox_substrate ? 1 : 0

  yaml_body = templatefile("${path.module}/canvas-config/agent-secrets.yaml", {
    namespace              = local.agent_sandbox_namespace
    llm_proxy_api_key      = base64encode(data.aws_ssm_parameter.agent_sandbox_llm_proxy_api_key[0].value)
    llm_proxy_url          = base64encode(data.aws_ssm_parameter.agent_sandbox_llm_proxy_url[0].value)
    keycloak_client_secret = base64encode(data.aws_ssm_parameter.agent_sandbox_keycloak_client_secret[0].value)
    tavily_api_key         = base64encode(var.enable_agent_sandbox_tavily ? data.aws_ssm_parameter.agent_sandbox_tavily_api_key[0].value : "")
    parallel_api_key       = base64encode(var.agent_sandbox_parallel_api_key)
  })

  depends_on = [kubectl_manifest.agent_sandbox_namespace]
}

# -----------------------------------------------------------------------------
# SSM output — EKS namespace name for the deploy pipeline to reference
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "agent_sandbox_namespace" {
  count = var.enable_agent_sandbox_substrate ? 1 : 0

  name        = "${local.ssm_prefix}/canvas/codegen-agent-sandbox/namespace"
  type        = "String"
  value       = local.agent_sandbox_namespace
  description = "Kubernetes namespace for on-demand agent pods (deploy-agent-to-eks.yml)"
  overwrite   = true

  tags = merge(var.tags, {
    Application = "canvas"
    Subsystem   = "codegen-agent-sandbox"
  })
}
