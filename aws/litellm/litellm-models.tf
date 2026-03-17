# =============================================================================
# LiteLLM Model Secrets from AWS Secrets Manager
# =============================================================================
# Reads API keys and endpoints from AWS Secrets Manager at Terraform apply time
# and injects them as environment variables into the LiteLLM Helm release.
#
# Secrets are referenced in the LiteLLM config via os.environ/VAR_NAME.
# For example, if litellm_model_secrets = { OPENAI_API_KEY = { secret_name = "riai/openai-api-key" } },
# then the model config can use: api_key = "os.environ/OPENAI_API_KEY"
#
# Supports two secret formats:
# - Plain text secrets: secret_key = "" (default)
# - JSON secrets: secret_key = "api_key" (extracts a specific key from JSON)
#
# SECURITY NOTE:
# - This pattern pulls secret values from AWS Secrets Manager into Terraform
#   via aws_secretsmanager_secret_version.secret_string and stores them in
#   local.resolved_model_secrets.
# - Once these locals are referenced by downstream resources, the resolved
#   secret values will be persisted in the Terraform state file.
# - Only use this approach if your Terraform backend is strongly protected:
#   encrypted at rest, access-controlled, and monitored, as it will contain
#   live API keys and other sensitive material.
# - If your security requirements prohibit secrets in Terraform state, prefer
#   a runtime secret mechanism (e.g., External Secrets operator or Secrets
#   Store CSI driver) so that Terraform only manages secret references/metadata.
# =============================================================================

# Read secrets from AWS Secrets Manager
data "aws_secretsmanager_secret_version" "model_secrets" {
  for_each  = var.litellm_model_secrets
  secret_id = each.value.secret_name
}

locals {
  # Resolve secret values
  # - Plain text secrets: use the secret string directly
  # - JSON secrets: extract the specified key from the JSON
  resolved_model_secrets = {
    for env_var, config in var.litellm_model_secrets :
    env_var => (
      config.secret_key != ""
      ? jsondecode(data.aws_secretsmanager_secret_version.model_secrets[env_var].secret_string)[config.secret_key]
      : data.aws_secretsmanager_secret_version.model_secrets[env_var].secret_string
    )
  }
}
