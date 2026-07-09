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

# Read MCP secrets from AWS Secrets Manager (legacy mode only)
# When enable_secrets_csi = true, secrets are mounted via CSI driver instead
data "aws_secretsmanager_secret_version" "mcp_secrets" {
  for_each  = var.enable_secrets_csi ? {} : var.litellm_mcp_secrets
  secret_id = each.value.secret_name
}

locals {
  # Resolve MCP secret values (legacy mode only)
  # When CSI is enabled, this map is empty - secrets come via envFrom instead
  # - Plain text secrets: use the secret string directly
  # - JSON secrets: extract the specified key from the JSON
  resolved_mcp_secrets = {
    for env_var, config in (var.enable_secrets_csi ? {} : var.litellm_mcp_secrets) :
    env_var => (
      config.secret_key != ""
      ? jsondecode(data.aws_secretsmanager_secret_version.mcp_secrets[env_var].secret_string)[config.secret_key]
      : data.aws_secretsmanager_secret_version.mcp_secrets[env_var].secret_string
    )
  }

  # Transform MCP server config to LiteLLM format
  # Use separate for loops with if filters to avoid type inconsistency errors
  
  # stdio servers: transport + command, args, env
  mcp_servers_stdio = {
    for name, config in var.litellm_mcp_servers :
    name => {
      alias       = config.alias != "" ? config.alias : name
      transport   = "stdio"
      command     = config.command
      args        = config.args
      env         = config.env
      description = config.description
    }
    if config.transport == "stdio"
  }

  # http/sse servers: transport + url with optional auth
  # Supports ${environment_name}, ${url_subdomain}, and ${domain_name} placeholders in URLs for environment-specific endpoints
  # - ${environment_name} = internal environment identifier (e.g., devops20)
  # - ${url_subdomain}    = external URL subdomain (e.g., devops20_bg, defaults to environment_name)
  # - ${domain_name}      = domain name (e.g., reinventionai.accenture.com)
  # auth_type defaults to "none" if not specified (LiteLLM requires explicit enum values)
  # For OAuth2 auth_type, include client_id, client_secret, oauth2_flow, token_url, scopes, static_headers, and mcp_info
  mcp_servers_http = {
    for name, config in var.litellm_mcp_servers :
    name => merge(
      {
        alias       = config.alias != "" ? config.alias : name
        transport   = config.transport
        url         = replace(replace(replace(config.url, "$${environment_name}", var.environment_name), "$${url_subdomain}", local.url_subdomain), "$${domain_name}", local.domain_name)
        auth_type   = config.auth_type != "" ? config.auth_type : "none"
        description = config.description
      },
      # Include auth_value if provided
      config.auth_value != "" ? { auth_value = config.auth_value } : {},
      # Include OAuth2-specific fields if auth_type is oauth2 (split into separate conditionals to avoid type mismatch)
      config.auth_type == "oauth2" ? { client_id = config.client_id } : {},
      config.auth_type == "oauth2" ? { client_secret = config.client_secret } : {},
      config.auth_type == "oauth2" && config.oauth2_flow != "" ? { oauth2_flow = config.oauth2_flow } : {},
      config.auth_type == "oauth2" && config.token_url != "" ? { token_url = config.token_url } : {},
      config.auth_type == "oauth2" && config.authorization_url != "" ? { authorization_url = config.authorization_url } : {},
      config.auth_type == "oauth2" && config.scope != "" ? { scope = config.scope } : {},
      config.auth_type == "oauth2" && length(config.scopes) > 0 ? { scopes = config.scopes } : {},
      # Include static_headers if provided (for any transport type)
      length(config.static_headers) > 0 ? { static_headers = config.static_headers } : {},
      # Include mcp_info if provided (for any transport type)
      length(config.mcp_info) > 0 ? { mcp_info = config.mcp_info } : {}
    )
    if contains(["http", "sse"], config.transport)
  }

  # Merge both server types into single config
  mcp_servers_config = merge(local.mcp_servers_stdio, local.mcp_servers_http)

  # MCP aliases mapping (alias -> server_name)
  # LiteLLM requires aliases to be defined separately in mcp_aliases
  # If no alias is specified, use the server name as the alias
  mcp_aliases_config = {
    for name, config in var.litellm_mcp_servers :
    (config.alias != "" ? config.alias : name) => name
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
