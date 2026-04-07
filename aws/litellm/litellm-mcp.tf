# =============================================================================
# LiteLLM MCP Server Secrets from AWS Secrets Manager
# =============================================================================
# Reads API keys for MCP servers from AWS Secrets Manager at Terraform apply
# time and injects them as environment variables into the LiteLLM Helm release.
#
# Secrets are referenced in MCP server env config via os.environ/VAR_NAME.
# For example, if litellm_mcp_secrets = { POLLINATIONS_API_KEY = { secret_name = "riai/pollinations-key" } },
# then the MCP server config can use: env = { POLLINATIONS_API_KEY = "os.environ/POLLINATIONS_API_KEY" }
#
# Supports two secret formats:
# - Plain text secrets: secret_key = "" (default)
# - JSON secrets: secret_key = "api_key" (extracts a specific key from JSON)
#
# SECURITY NOTE:
# - Same security considerations as litellm_model_secrets apply here.
# - Resolved secret values will be stored in Terraform state.
# - Only use this approach if your Terraform backend is strongly protected.
# =============================================================================

# Read MCP secrets from AWS Secrets Manager
data "aws_secretsmanager_secret_version" "mcp_secrets" {
  for_each  = var.litellm_mcp_secrets
  secret_id = each.value.secret_name
}

locals {
  # Resolve MCP secret values
  # - Plain text secrets: use the secret string directly
  # - JSON secrets: extract the specified key from the JSON
  resolved_mcp_secrets = {
    for env_var, config in var.litellm_mcp_secrets :
    env_var => (
      config.secret_key != ""
      ? jsondecode(data.aws_secretsmanager_secret_version.mcp_secrets[env_var].secret_string)[config.secret_key]
      : data.aws_secretsmanager_secret_version.mcp_secrets[env_var].secret_string
    )
  }

  # Transform MCP server config to LiteLLM format
  # stdio servers need: transport_type, stdio_config (with command, args, env)
  # http/sse servers need: url, transport_type, auth_type, auth_value (as applicable)
  mcp_servers_config = {
    for name, config in var.litellm_mcp_servers :
    name => merge(
      # transport type (required)
      { transport_type = config.transport },
      # description (optional)
      config.description != "" ? { description = config.description } : {},
      # stdio server: include stdio_config as nested object
      config.transport == "stdio" ? {
        stdio_config = {
          command = config.command
          args    = config.args
          env     = config.env
        }
      } : {},
      # http/sse server attributes
      contains(["http", "sse"], config.transport) ? { url = config.url } : {},
      contains(["http", "sse"], config.transport) && config.auth_type != "" ? { auth_type = config.auth_type } : {},
      contains(["http", "sse"], config.transport) && config.auth_value != "" ? { auth_value = config.auth_value } : {}
    )
  }
}

# =============================================================================
# IAM Policy: Secrets Manager Read Access for MCP Secrets
# =============================================================================
# Grants LiteLLM pods permission to read MCP-related secrets at runtime.
# This is optional since secrets are resolved at apply time, but enables
# future use cases where pods might need to refresh secrets.
# =============================================================================

data "aws_iam_policy_document" "litellm_mcp_secrets" {
  count = var.enable_irsa && length(var.litellm_mcp_secrets) > 0 ? 1 : 0

  statement {
    sid    = "MCPSecretsManagerRead"
    effect = "Allow"
    actions = [
      "secretsmanager:GetSecretValue",
      "secretsmanager:DescribeSecret"
    ]
    resources = [
      for env_var, secret_config in var.litellm_mcp_secrets :
      "arn:aws:secretsmanager:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:secret:${secret_config.secret_name}-*"
    ]
  }
}

resource "aws_iam_policy" "litellm_mcp_secrets" {
  count = var.enable_irsa && length(var.litellm_mcp_secrets) > 0 ? 1 : 0

  name        = "${var.environment_name}-litellm-mcp-secrets"
  description = "Allow LiteLLM pods to read MCP API keys from Secrets Manager"
  policy      = data.aws_iam_policy_document.litellm_mcp_secrets[0].json

  tags = local.common_tags
}

resource "aws_iam_role_policy_attachment" "litellm_mcp_secrets" {
  count = var.enable_irsa && length(var.litellm_mcp_secrets) > 0 ? 1 : 0

  role       = aws_iam_role.litellm[0].name
  policy_arn = aws_iam_policy.litellm_mcp_secrets[0].arn
}
